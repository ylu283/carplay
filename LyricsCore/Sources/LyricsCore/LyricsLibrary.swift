import Foundation

/// What asking for a track's 同步歌词 came back with.
public enum LyricsAnswer: Equatable, Sendable {
    case found(SyncedLyrics)
    /// There are no 同步歌词 that fit this track.
    case noSyncedLyrics
    /// The lyrics service could not be reached or misbehaved; worth asking again soon.
    case failed
}

/// The 同步歌词 kept on this device, so a track heard before needs no network.
///
/// Lyrics that were found are kept for good. A track found to have none is remembered too, and the
/// lyrics service is not asked about it again until `retryMissingAfter` has passed.
public struct LyricsLibrary: Sendable {
    private let directory: URL
    private let retryMissingAfter: TimeInterval

    /// - Parameter directory: where the lyrics are kept, one small file per track. Created when needed.
    public init(directory: URL, retryMissingAfter: TimeInterval = 7 * 24 * 60 * 60) {
        self.directory = directory
        self.retryMissingAfter = retryMissingAfter
    }

    /// The track's 同步歌词 from this device when it has an answer, otherwise from `fetch`.
    public func lyrics(
        for track: Track, now: Date, fetch: (Track) async -> LyricsAnswer
    ) async -> LyricsAnswer {
        if let kept = read(track) {
            if let lines = kept.lines { return .found(SyncedLyrics(lines: lines)) }
            if now.timeIntervalSince(kept.checkedAt) < retryMissingAfter { return .noSyncedLyrics }
        }
        let answer = await fetch(track)
        switch answer {
        case .found(let lyrics): write(Entry(lines: lyrics.lines, checkedAt: now), for: track)
        case .noSyncedLyrics: write(Entry(lines: nil, checkedAt: now), for: track)
        case .failed: break
        }
        return answer
    }

    /// What is kept about one track.
    private struct Entry: Codable {
        /// The 同步歌词; nil when the track was found to have none.
        let lines: [LyricLine]?
        let checkedAt: Date
    }

    private func read(_ track: Track) -> Entry? {
        // A missing or unreadable file is the same as never having asked.
        (try? Data(contentsOf: file(for: track))).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }

    private func write(_ entry: Entry, for track: Track) {
        // Failing to keep an answer only costs another request next time.
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(entry).write(to: file(for: track), options: .atomic)
    }

    private func file(for track: Track) -> URL {
        // Spotify IDs are letters and digits; drop anything else so the ID cannot name another path.
        let name = track.id.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return directory.appendingPathComponent(name + ".json")
    }
}
