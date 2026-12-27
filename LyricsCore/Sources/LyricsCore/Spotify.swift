import CryptoKit
import Foundation

/// A piece of music, as far as finding its lyrics is concerned.
public struct Track: Equatable, Sendable {
    public let id: String
    public let name: String
    public let artists: [String]
    public let album: String
    public let duration: TimeInterval

    public init(id: String, name: String, artists: [String], album: String, duration: TimeInterval) {
        self.id = id
        self.name = name
        self.artists = artists
        self.album = album
        self.duration = duration
    }
}

/// The 播放状态 as Spotify reports it.
public struct SpotifyPlayback: Equatable, Sendable {
    /// The track being played; nil for anything that is not music (podcast, advert) or that Spotify
    /// has no identity for (a file from the listener's own device).
    public let track: Track?
    public let position: TimeInterval
    public let isPlaying: Bool

    /// Reads the body of Spotify's playback state response. An empty body means nothing is playing.
    public static func decode(_ data: Data) throws -> SpotifyPlayback? {
        guard !data.isEmpty else { return nil }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let track: Track? = response.currently_playing_type == "track"
            ? response.item.flatMap { item in item.id.map { (item, $0) } }.map {
                Track(
                    id: $1, name: $0.name, artists: $0.artists.map(\.name),
                    album: $0.album.name, duration: TimeInterval($0.duration_ms) / 1000)
            }
            : nil
        return SpotifyPlayback(
            track: track,
            position: TimeInterval(response.progress_ms ?? 0) / 1000,
            isPlaying: response.is_playing)
    }

    private struct Response: Decodable {
        let progress_ms: Int?
        let is_playing: Bool
        let currently_playing_type: String?
        let item: Item?

        struct Item: Decodable {
            let id: String?
            let name: String
            let duration_ms: Int
            let album: Named
            let artists: [Named]
        }

        struct Named: Decodable {
            let name: String
        }
    }
}

/// Proof Key for Code Exchange (RFC 7636), used to sign in without a client secret.
public enum PKCE {
    public static func makeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        for index in bytes.indices { bytes[index] = UInt8.random(in: .min ... .max) }
        return base64URL(Data(bytes))
    }

    public static func challenge(forVerifier verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// How long to wait before asking Spotify for the 播放状态 again.
public enum PollPacing {
    public enum Outcome: Equatable, Sendable {
        case answered
        case failed
        case rateLimited(retryAfter: TimeInterval?)
    }

    /// Also the longest a pause, seek or track change can go unnoticed.
    static let interval: TimeInterval = 2
    static let rateLimitFallback: TimeInterval = 30

    public static func delay(after outcome: Outcome) -> TimeInterval {
        switch outcome {
        case .answered, .failed:
            return interval
        case .rateLimited(let retryAfter):
            return max(interval, retryAfter ?? rateLimitFallback)
        }
    }
}
