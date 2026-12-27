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

/// Where playback was at a known moment, and whether it was moving.
public struct PlaybackObservation: Equatable, Sendable {
    public let position: TimeInterval
    public let isPlaying: Bool
    public let observedAt: Date

    public init(position: TimeInterval, isPlaying: Bool = true, observedAt: Date) {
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
}

/// The card content for a moment in time.
public struct CardFrame: Equatable, Sendable {
    public let content: CardContent
    /// When the content next differs from this frame; nil when it never will.
    public let nextChange: Date?
}

/// Decides what the 歌词卡片 shows from 同步歌词 and the observed playback position.
public struct LyricsEngine: Sendable {
    private var lyrics: SyncedLyrics?
    private var observation: PlaybackObservation?

    public init(lyrics: SyncedLyrics? = nil, observation: PlaybackObservation? = nil) {
        self.lyrics = lyrics
        self.observation = observation
    }

    /// Sets the 同步歌词 of the track being played; nil when it has none (or none yet).
    public mutating func setLyrics(_ lyrics: SyncedLyrics?) {
        self.lyrics = lyrics
    }

    /// Records where playback is now; nil when nothing is playing.
    public mutating func observe(_ observation: PlaybackObservation?) {
        self.observation = observation
    }

    public func frame(at now: Date) -> CardFrame {
        guard let lines = lyrics?.lines, let observation else {
            return CardFrame(content: CardContent(currentLine: .placeholder, nextLine: nil), nextChange: nil)
        }
        let position = observation.position(at: now)
        // Index of the 当前行; nil while playback is still before the first line.
        let current = lines.lastIndex { $0.start <= position }
        let next = current.map { $0 + 1 } ?? 0
        let hasNext = next < lines.count
        return CardFrame(
            content: CardContent(
                currentLine: current.map { .lyric(lines[$0].text) } ?? .placeholder,
                nextLine: hasNext ? .lyric(lines[next].text) : nil),
            nextChange: hasNext && observation.isPlaying
                ? observation.observedAt + (lines[next].start - observation.position)
                : nil)
    }
}
