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

/// Where playback was at a known moment.
public struct PlaybackObservation: Equatable, Sendable {
    public let position: TimeInterval
    public let observedAt: Date

    public init(position: TimeInterval, observedAt: Date) {
        self.position = position
        self.observedAt = observedAt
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
    private let lyrics: SyncedLyrics
    private let observation: PlaybackObservation

    public init(lyrics: SyncedLyrics, observation: PlaybackObservation) {
        self.lyrics = lyrics
        self.observation = observation
    }

    public func frame(at now: Date) -> CardFrame {
        let position = observation.position + now.timeIntervalSince(observation.observedAt)
        let lines = lyrics.lines
        // Index of the 当前行; nil while playback is still before the first line.
        let current = lines.lastIndex { $0.start <= position }
        let upcoming = current.map { $0 + 1 } ?? 0
        let hasUpcoming = upcoming < lines.count
        return CardFrame(
            content: CardContent(
                currentLine: current.map { .lyric(lines[$0].text) } ?? .placeholder,
                nextLine: hasUpcoming ? .lyric(lines[upcoming].text) : nil),
            nextChange: hasUpcoming
                ? observation.observedAt + (lines[upcoming].start - observation.position)
                : nil)
    }
}
