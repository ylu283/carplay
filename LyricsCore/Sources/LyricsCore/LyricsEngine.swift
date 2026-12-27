import Foundation

/// One line of 同步歌词: its text and the playback position at which it starts.
public struct LyricLine: Equatable, Sendable, Codable {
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
        /// How long a line stays up before a long wait for the next one turns it into the 占位.
        public var lineLinger: TimeInterval = 10
        /// The wait must still have this long to run at that point; shorter waits keep the line up.
        public var interludeLeadTime: TimeInterval = 10

        public init() {}
    }

    private let tuning: Tuning
    /// What the card shows over the course of the track whose 同步歌词 the engine holds.
    private var timeline: [Stretch] = []
    private var lyricsTrackID: String?
    private var observation: PlaybackObservation?

    public init(tuning: Tuning = Tuning()) {
        self.tuning = tuning
    }

    /// Supplies the 同步歌词 of a track; nil when it has none. They are shown only while that track plays.
    public mutating func setLyrics(_ lyrics: SyncedLyrics?, forTrack trackID: String) {
        timeline = lyrics.map(timeline(for:)) ?? []
        lyricsTrackID = trackID
    }

    /// Records the latest 播放状态; nil when it cannot be known (signed out), which clears the card.
    ///
    /// 校准: a different track, a pause or resume, or a position further from the expected one than
    /// the threshold re-locates the 当前行. Anything smaller is measurement noise: it never changes
    /// what the card shows now, only sharpens the timing of the changes still to come.
    public mutating func observe(_ new: PlaybackObservation?) {
        if let new, let drift = drift(of: new), abs(drift) <= tuning.calibrationThreshold {
            var refined = self
            refined.observation = new
            guard refined.frame(at: new.observedAt).content == frame(at: new.observedAt).content else { return }
        }
        observation = new
    }

    /// How far ahead of where the engine expects playback to be an observation is, in seconds
    /// (negative when behind); nil when there is nothing to compare it with (another track, a pause
    /// or resume, or no earlier observation).
    public func drift(of new: PlaybackObservation) -> TimeInterval? {
        guard let expected = observation, new.trackID == expected.trackID, new.isPlaying == expected.isPlaying
        else { return nil }
        return new.position - expected.position(at: new.observedAt)
    }

    /// Records that Spotify reports nothing playing, which it does a few seconds into a pause.
    /// The card holds the line it had reached, as it does while paused.
    public mutating func observeNothingPlaying(at now: Date) {
        guard let last = observation, last.isPlaying else { return }
        observation = PlaybackObservation(
            trackID: last.trackID, position: last.position(at: now), isPlaying: false, observedAt: now)
    }

    public func frame(at now: Date) -> CardFrame {
        guard let observation else {
            return CardFrame(
                content: CardContent(currentLine: .placeholder, nextLine: nil, isDimmed: true), nextChange: nil)
        }
        let isDimmed = !observation.isPlaying
        guard let trackID = observation.trackID, trackID == lyricsTrackID,
              let current = timeline.lastIndex(where: { $0.start <= observation.position(at: now) })
        else {
            return CardFrame(
                content: CardContent(currentLine: .placeholder, nextLine: nil, isDimmed: isDimmed), nextChange: nil)
        }
        let following = current + 1 < timeline.count ? timeline[current + 1] : nil
        return CardFrame(
            content: CardContent(
                currentLine: timeline[current].currentLine, nextLine: timeline[current].nextLine,
                isDimmed: isDimmed),
            nextChange: observation.isPlaying
                ? following.map { observation.observedAt + ($0.start - observation.position) }
                : nil)
    }

    /// A span of the track during which the card shows the same thing.
    private struct Stretch: Sendable {
        let start: TimeInterval
        let currentLine: CardLine
        let nextLine: CardLine?
    }

    /// Lays out the 占位 rules over a track: before the first line, during interludes (an empty line,
    /// or a long wait for the next line) and once the last line has had its time.
    private func timeline(for lyrics: SyncedLyrics) -> [Stretch] {
        let lines = lyrics.lines
        guard !lines.isEmpty else { return [] }
        /// The next line that will be sung after `index`, skipping interludes.
        func lineSung(after index: Int) -> CardLine? {
            lines[(index + 1)...].first { !$0.text.isEmpty }.map { .lyric($0.text) }
        }
        var timeline = [Stretch(start: -.infinity, currentLine: .placeholder, nextLine: lineSung(after: -1))]
        func add(_ stretch: Stretch) {
            if stretch.currentLine != timeline.last?.currentLine || stretch.nextLine != timeline.last?.nextLine {
                timeline.append(stretch)
            }
        }
        for (index, line) in lines.enumerated() {
            let nextLine = lineSung(after: index)
            guard !line.text.isEmpty else {
                add(Stretch(start: line.start, currentLine: .placeholder, nextLine: nextLine))
                continue
            }
            add(Stretch(start: line.start, currentLine: .lyric(line.text), nextLine: nextLine))
            let nextStart = index + 1 < lines.count ? lines[index + 1].start : .infinity
            if nextStart - line.start >= tuning.lineLinger + tuning.interludeLeadTime {
                add(Stretch(start: line.start + tuning.lineLinger, currentLine: .placeholder, nextLine: nextLine))
            }
        }
        return timeline
    }
}
