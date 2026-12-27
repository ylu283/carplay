import Foundation
import LyricsCore
import Security

/// Signs in to Spotify (authorization code with PKCE, no client secret) and keeps the session alive.
/// The refresh token lives in the keychain; access tokens stay in memory.
@MainActor
final class SpotifyAuth: ObservableObject {
    enum AuthError: LocalizedError {
        case notConfigured
        case notSignedIn
        case signInRejected(String)
        case tokenRequestFailed(Int)
        case rateLimited(retryAfter: TimeInterval?)

        var errorDescription: String? {
            switch self {
            case .notConfigured: return "App 构建时没有配置 Spotify Client ID。"
            case .notSignedIn: return "需要登录 Spotify。"
            case .signInRejected(let reason): return "Spotify 登录没有完成（\(reason)）。"
            case .tokenRequestFailed(let status): return "Spotify 登录失败（\(status)）。"
            case .rateLimited: return "Spotify 暂时限制了请求，请稍后再试。"
            }
        }
    }

    /// Where Spotify sends the browser after sign-in; must match the app's Spotify dashboard entry.
    let redirectURI: String
    var callbackScheme: String { URL(string: redirectURI)?.scheme ?? "" }
    private static let scopes = "user-read-playback-state user-read-currently-playing"
    private static let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!

    @Published private(set) var isSignedIn: Bool
    /// True when Spotify stopped accepting the session, until the user signs in again or signs out.
    @Published private(set) var sessionExpired = false

    private let clientID: String
    private let keychain = KeychainItem(service: "local.lyricscard.spotify", account: "refresh-token")
    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var pendingVerifier: String?
    private var pendingState: String?
    /// Bumped on sign-out so a token reply already on its way cannot sign the user back in.
    private var sessionEpoch = 0

    init() {
        clientID = (Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String) ?? ""
        redirectURI = (Bundle.main.object(forInfoDictionaryKey: "SpotifyRedirectURI") as? String) ?? ""
        isSignedIn = keychain.read() != nil
    }

    /// The page to open in the browser to begin signing in.
    func beginSignIn() throws -> URL {
        guard !clientID.isEmpty, !callbackScheme.isEmpty else { throw AuthError.notConfigured }
        let verifier = PKCE.makeVerifier()
        let state = PKCE.makeVerifier()
        pendingVerifier = verifier
        pendingState = state
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(forVerifier: verifier)),
        ]
        return components.url!
    }

    /// Completes signing in from the URL Spotify redirected to.
    func finishSignIn(callback: URL) async throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let verifier = pendingVerifier, value("state") == pendingState else {
            throw AuthError.signInRejected("state mismatch")
        }
        pendingVerifier = nil
        pendingState = nil
        guard let code = value("code") else {
            throw AuthError.signInRejected(value("error") ?? "no code")
        }
        try await requestTokens([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ])
    }

    func signOut() {
        sessionEpoch += 1
        keychain.delete()
        discardAccessToken()
        isSignedIn = false
        sessionExpired = false
    }

    /// A token good for at least the next minute, refreshing it first if needed.
    func validAccessToken() async throws -> String {
        if let accessToken, accessTokenExpiry.timeIntervalSinceNow > 60 {
            return accessToken
        }
        guard let refreshToken = keychain.read() else {
            if isSignedIn { sessionExpired = true }
            isSignedIn = false
            throw AuthError.notSignedIn
        }
        try await requestTokens([
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ])
        guard let accessToken else { throw AuthError.notSignedIn }
        return accessToken
    }

    /// Forgets the access token so the next request refreshes it.
    func discardAccessToken() {
        accessToken = nil
        accessTokenExpiry = .distantPast
    }

    private func requestTokens(_ form: [String: String]) async throws {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
            .data(using: .utf8)

        let epoch = sessionEpoch
        // Spotify may hand out a new refresh token with this reply. Run the request in its own task
        // so that cancelling the caller (a 行程 ending) cannot drop a reply that is already on its way.
        let (data, response) = try await Task { try await URLSession.shared.data(for: request) }.value
        guard epoch == sessionEpoch else { throw AuthError.notSignedIn }

        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard status == 200 else {
            if status == 429 {
                throw AuthError.rateLimited(
                    retryAfter: http?.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
            }
            if (try? JSONDecoder().decode(TokenFailure.self, from: data))?.error == "invalid_grant" {
                // The refresh token is no longer accepted; signing in again is the only way forward.
                signOut()
                sessionExpired = true
                throw AuthError.notSignedIn
            }
            throw AuthError.tokenRequestFailed(status)
        }
        let tokens = try JSONDecoder().decode(TokenResponse.self, from: data)
        if let refreshToken = tokens.refresh_token, !keychain.write(refreshToken), keychain.read() == nil {
            throw AuthError.tokenRequestFailed(status)
        }
        accessToken = tokens.access_token
        accessTokenExpiry = Date().addingTimeInterval(TimeInterval(tokens.expires_in))
        isSignedIn = true
        sessionExpired = false
    }

    private struct TokenFailure: Decodable {
        let error: String
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }
}

/// One secret string in the keychain.
struct KeychainItem {
    let service: String
    let account: String

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read() -> String? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Stores the value, replacing any existing one. Returns whether it was stored.
    @discardableResult
    func write(_ value: String) -> Bool {
        let data = Data(value.utf8)
        let updated = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        var attributes = query
        attributes[kSecValueData as String] = data
        // Readable while the phone is locked, so a 行程 can refresh the session in the background.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
