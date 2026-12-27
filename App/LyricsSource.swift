import Foundation
import LyricsCore

/// Finds 同步歌词 for a track on LRCLIB.
struct LyricsSource {
    enum Answer {
        case found(SyncedLyrics)
        /// The service answered and has no 同步歌词 that fit this track.
        case noSyncedLyrics
        /// The service could not be reached or misbehaved; worth asking again later.
        case failed
    }

    func lyrics(for track: Track) async -> Answer {
        switch await get(LRCLIB.exactMatchURL(for: track)) {
        case .body(let data):
            if let lyrics = try? LRCLIB.lyrics(fromRecord: data, for: track) { return .found(lyrics) }
        case .notFound, .refused:
            break
        case .unreachable:
            return .failed
        }
        // No exact record, or one without usable 同步歌词: look through the search results instead.
        switch await get(LRCLIB.searchURL(for: track)) {
        case .body(let data):
            do {
                return try LRCLIB.lyrics(fromSearchResults: data, for: track).map(Answer.found) ?? .noSyncedLyrics
            } catch {
                return .failed
            }
        case .notFound, .refused:
            return .noSyncedLyrics
        case .unreachable:
            return .failed
        }
    }

    private enum Response {
        case body(Data)
        case notFound
        /// The service answered but will not serve this request; asking again will not help.
        case refused
        /// No answer, or the service is in trouble; worth asking again later.
        case unreachable
    }

    private func get(_ url: URL) async -> Response {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        // LRCLIB asks clients to identify themselves; this names the app and nothing about its user.
        request.setValue("LyricsCard/0.1", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .unreachable }
        switch status {
        case 200: return .body(data)
        case 404: return .notFound
        case 429, 500...: return .unreachable
        default: return .refused
        }
    }
}
