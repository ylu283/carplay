import Foundation
import LyricsCore

/// Asks Spotify for the 播放状态.
@MainActor
final class SpotifyPlaybackSource {
    enum Answer {
        /// What is playing, or nil when nothing is.
        case playback(SpotifyPlayback?, receivedAt: Date)
        case rateLimited(retryAfter: TimeInterval?)
        case signedOut
        case failed
    }

    private static let playerURL = URL(string: "https://api.spotify.com/v1/me/player?additional_types=track,episode")!
    private let auth: SpotifyAuth

    init(auth: SpotifyAuth) {
        self.auth = auth
    }

    func fetch() async -> Answer {
        let token: String
        do {
            token = try await auth.validAccessToken()
        } catch SpotifyAuth.AuthError.notSignedIn, SpotifyAuth.AuthError.notConfigured {
            return .signedOut
        } catch {
            return auth.isSignedIn ? .failed : .signedOut
        }

        var request = URLRequest(url: Self.playerURL)
        request.timeoutInterval = 8
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let sentAt = Date()
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return .failed }
        // Spotify measured the position somewhere between sending and receiving; split the difference.
        let receivedAt = sentAt.addingTimeInterval(Date().timeIntervalSince(sentAt) / 2)

        switch http.statusCode {
        case 200:
            guard let playback = try? SpotifyPlayback.decode(data) else { return .failed }
            return .playback(playback, receivedAt: receivedAt)
        case 204:
            return .playback(nil, receivedAt: receivedAt)
        case 401:
            auth.discardAccessToken()
            return .failed
        case 429:
            return .rateLimited(retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
        default:
            return .failed
        }
    }
}
