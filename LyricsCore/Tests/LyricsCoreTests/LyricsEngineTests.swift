import Foundation
import Testing
import LyricsCore

/// A song whose 当前行 changes at 10 s, 14 s and 20 s.
private let song = SyncedLyrics(lines: [
    LyricLine(start: 10, text: "first"),
    LyricLine(start: 14, text: "second"),
    LyricLine(start: 20, text: "third"),
])

/// Playback that was at position 0 when the clock read `t0`.
private let t0 = Date(timeIntervalSince1970: 1_000_000)
private func engine() -> LyricsEngine {
    LyricsEngine(lyrics: song, observation: PlaybackObservation(position: 0, observedAt: t0))
}

@Test func showsTheLineBeingSungAndTheOneAfterIt() {
    let frame = engine().frame(at: t0 + 11)

    #expect(frame.content.currentLine == .lyric("first"))
    #expect(frame.content.nextLine == .lyric("second"))
}

@Test func advancesToTheNextLineAtItsStart() {
    #expect(engine().frame(at: t0 + 13.9).content.currentLine == .lyric("first"))

    let frame = engine().frame(at: t0 + 14)

    #expect(frame.content.currentLine == .lyric("second"))
    #expect(frame.content.nextLine == .lyric("third"))
}

@Test func saysWhenTheCardNextChanges() {
    #expect(engine().frame(at: t0 + 11).nextChange == t0 + 14)
    #expect(engine().frame(at: t0 + 14).nextChange == t0 + 20)
}

@Test func showsPlaceholderWithFirstLineNextBeforeTheLyricsStart() {
    let frame = engine().frame(at: t0 + 3)

    #expect(frame.content.currentLine == .placeholder)
    #expect(frame.content.nextLine == .lyric("first"))
    #expect(frame.nextChange == t0 + 10)
}

@Test func staysOnTheLastLineWithNoNextLine() {
    let frame = engine().frame(at: t0 + 45)

    #expect(frame.content.currentLine == .lyric("third"))
    #expect(frame.content.nextLine == nil)
    #expect(frame.nextChange == nil)
}

@Test func followsPlaybackObservedMidSong() {
    let midSong = LyricsEngine(lyrics: song, observation: PlaybackObservation(position: 13, observedAt: t0))

    let frame = midSong.frame(at: t0 + 2)

    #expect(frame.content.currentLine == .lyric("second"))
    #expect(frame.nextChange == t0 + 7)
}

// MARK: - Following observed playback

@Test func followsTheMostRecentPlaybackObservation() {
    var engine = engine()

    // Twelve seconds in, Spotify reports the listener has jumped ahead to 0:15.
    engine.observe(PlaybackObservation(position: 15, isPlaying: true, observedAt: t0 + 12))

    let frame = engine.frame(at: t0 + 13)
    #expect(frame.content.currentLine == .lyric("second"))
    #expect(frame.nextChange == t0 + 17)
}

@Test func holdsItsPlaceWhilePlaybackIsPaused() {
    var engine = engine()
    engine.observe(PlaybackObservation(position: 11, isPlaying: false, observedAt: t0 + 11))

    let frame = engine.frame(at: t0 + 60)

    #expect(frame.content.currentLine == .lyric("first"))
    #expect(frame.nextChange == nil)
}

@Test func showsOnlyThePlaceholderWhenNothingIsPlaying() {
    var engine = engine()
    engine.observe(nil)

    let frame = engine.frame(at: t0 + 11)

    #expect(frame.content.currentLine == .placeholder)
    #expect(frame.content.nextLine == nil)
    #expect(frame.nextChange == nil)
}

@Test func tracksASequenceOfObservationsThroughSeekPauseAndResume() {
    var engine = LyricsEngine(lyrics: song)
    #expect(engine.frame(at: t0).content.currentLine == .placeholder)

    // Playing from the top.
    engine.observe(PlaybackObservation(position: 0, isPlaying: true, observedAt: t0))
    #expect(engine.frame(at: t0 + 10.5).content.currentLine == .lyric("first"))

    // Five seconds later Spotify reports 0:21: the listener dragged forward.
    engine.observe(PlaybackObservation(position: 21, isPlaying: true, observedAt: t0 + 15))
    #expect(engine.frame(at: t0 + 15).content.currentLine == .lyric("third"))

    // Dragged back to 0:12, then paused there.
    engine.observe(PlaybackObservation(position: 12, isPlaying: false, observedAt: t0 + 20))
    #expect(engine.frame(at: t0 + 300).content.currentLine == .lyric("first"))

    // Resumed five minutes later from the same spot.
    engine.observe(PlaybackObservation(position: 12, isPlaying: true, observedAt: t0 + 320))
    #expect(engine.frame(at: t0 + 321).content.currentLine == .lyric("first"))
    #expect(engine.frame(at: t0 + 322).content.currentLine == .lyric("second"))
    #expect(engine.frame(at: t0 + 322).nextChange == t0 + 328)
}
