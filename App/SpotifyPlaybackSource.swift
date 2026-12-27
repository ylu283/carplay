import Foundation
import LyricsCore

/// Asks Spotify for the 播放状态.
@MainActor
final class SpotifyPlaybackSource {
    enum Answer {
        /// What is playing (nil when nothing is) and our best estimate of when Spotify measured it.
        case playback(SpotifyPlayback?, measuredAt: Date)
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
        } catch SpotifyAuth.AuthError.rateLimited(let retryAfter) {
            return .rateLimited(retryAfter: retryAfter)
        } catch {
            return auth.isSignedIn ? .failed : .signedOut
        }

        var request = URLRequest(url: Self.playerURL)
        request.timeoutInterval = 8
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let sentAt = Date()
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return .failed }
        // Timed by our own clock, not Spotify's timestamp field. The position was measured somewhere
        // between sending and receiving, so split the difference.
        let measuredAt = sentAt.addingTimeInterval(Date().timeIntervalSince(sentAt) / 2)

        switch http.statusCode {
        case 200:
            guard let playback = try? SpotifyPlayback.decode(data) else { return .failed }
            return .playback(playback, measuredAt: measuredAt)
        case 204:
            return .playback(nil, measuredAt: measuredAt)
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
