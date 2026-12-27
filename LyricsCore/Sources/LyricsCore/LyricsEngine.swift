import Foundation

/// One line of 同步歌词: its text and the playback position at which it starts.
public struct LyricLine: Equatable, Sendable {
    public let start: TimeInterval
    public let text: String

    public init(start: TimeInterval, text: String) {
        self.start = start
        self.text = text
    }
}

/// 同步歌词 for one track, ordered by start position.
public struct SyncedLyrics: Equatable, Sendable {
    public let lines: [LyricLine]

    public init(lines: [LyricLine]) {
        self.lines = lines.sorted { $0.start < $1.start }
    }
}

/// Which track was playing, where in it, and whether it was moving, at a known moment.
public struct PlaybackObservation: Equatable, Sendable {
    /// The track being played; nil for anything that is not music (podcast, advert).
    public let trackID: String?
    public let position: TimeInterval
    public let isPlaying: Bool
    public let observedAt: Date

    public init(trackID: String?, position: TimeInterval, isPlaying: Bool = true, observedAt: Date) {
        self.trackID = trackID
        self.position = position
        self.isPlaying = isPlaying
        self.observedAt = observedAt
    }

    /// The playback position at `now`, assuming nothing changed since the observation.
    func position(at now: Date) -> TimeInterval {
        isPlaying ? position + now.timeIntervalSince(observedAt) : position
    }
}

/// What one row of the 歌词卡片 shows.
public enum CardLine: Equatable, Sendable {
    case lyric(String)
    case placeholder
}

/// What the 歌词卡片 shows: the 当前行 and, when there is one, the 下一行.
public struct CardContent: Equatable, Sendable {
    public let currentLine: CardLine
    public let nextLine: CardLine?
    /// True while playback is not moving (paused, or nothing playing).
    public let isDimmed: Bool
}

/// The card content for a moment in time.
public struct CardFrame: Equatable, Sendable {
    public let content: CardContent
    /// When the content next differs from this frame; nil when it never will.
    public let nextChange: Date?
}

/// Decides what the 歌词卡片 shows from 同步歌词 and the observed 播放状态.
public struct LyricsEngine: Sendable {
    /// The adjustable thresholds, all in seconds.
    public struct Tuning: Sendable {
        /// 校准 happens when playback is further than this from where it was expected to be.
        public var calibrationThreshold: TimeInterval = 1

        public init() {}
    }

    private let tuning: Tuning
    private var lyrics: SyncedLyrics?
    private var lyricsTrackID: String?
    private var observation: PlaybackObservation?

    public init(tuning: Tuning = Tuning()) {
        self.tuning = tuning
    }

    /// Supplies the 同步歌词 of a track; nil when it has none. They are shown only while that track plays.
    public mutating func setLyrics(_ lyrics: SyncedLyrics?, forTrack trackID: String) {
        self.lyrics = lyrics
        lyricsTrackID = trackID
    }

    /// Records the latest 播放状态; nil when nothing is playing.
    ///
    /// 校准: a different track, a pause or resume, or a position further from the expected one than
    /// the threshold re-locates the 当前行. Anything smaller is measurement noise and changes nothing.
    public mutating func observe(_ new: PlaybackObservation?) {
        if let new, let expected = observation,
           new.trackID == expected.trackID, new.isPlaying == expected.isPlaying,
           abs(new.position - expected.position(at: new.observedAt)) <= tuning.calibrationThreshold {
            return
        }
        observation = new
    }

    public func frame(at now: Date) -> CardFrame {
        guard let observation else {
            return CardFrame(
                content: CardContent(currentLine: .placeholder, nextLine: nil, isDimmed: true), nextChange: nil)
        }
        let isDimmed = !observation.isPlaying
        guard let lines = lyrics?.lines, let trackID = observation.trackID, trackID == lyricsTrackID else {
            return CardFrame(
                content: CardContent(currentLine: .placeholder, nextLine: nil, isDimmed: isDimmed), nextChange: nil)
        }
        let position = observation.position(at: now)
        // Index of the 当前行; nil while playback is still before the first line.
        let current = lines.lastIndex { $0.start <= position }
        let next = current.map { $0 + 1 } ?? 0
        let hasNext = next < lines.count
        return CardFrame(
            content: CardContent(
                currentLine: current.map { .lyric(lines[$0].text) } ?? .placeholder,
                nextLine: hasNext ? .lyric(lines[next].text) : nil,
                isDimmed: isDimmed),
            nextChange: hasNext && observation.isPlaying
                ? observation.observedAt + (lines[next].start - observation.position)
                : nil)
    }
}
