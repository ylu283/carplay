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
    engine(observing: playback(at: 0, observedAt: t0))
}

private func engine(observing observation: PlaybackObservation) -> LyricsEngine {
    var engine = LyricsEngine()
    engine.observe(observation)
    engine.setLyrics(song, forTrack: "song")
    return engine
}

/// An observation of the track the test song belongs to.
private func playback(
    at position: TimeInterval, isPlaying: Bool = true, observedAt: Date, track: String? = "song"
) -> PlaybackObservation {
    PlaybackObservation(trackID: track, position: position, isPlaying: isPlaying, observedAt: observedAt)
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

@Test func showsTheLastLineWithNoNextLine() {
    let frame = engine().frame(at: t0 + 21)

    #expect(frame.content.currentLine == .lyric("third"))
    #expect(frame.content.nextLine == nil)
}

@Test func followsPlaybackObservedMidSong() {
    let midSong = engine(observing: playback(at: 13, observedAt: t0))

    let frame = midSong.frame(at: t0 + 2)

    #expect(frame.content.currentLine == .lyric("second"))
    #expect(frame.nextChange == t0 + 7)
}

// MARK: - Following observed playback

@Test func followsTheMostRecentPlaybackObservation() {
    var engine = engine()

    // Twelve seconds in, Spotify reports the listener has jumped ahead to 0:15.
    engine.observe(playback(at: 15, isPlaying: true, observedAt: t0 + 12))

    let frame = engine.frame(at: t0 + 13)
    #expect(frame.content.currentLine == .lyric("second"))
    #expect(frame.nextChange == t0 + 17)
}

@Test func holdsItsPlaceWhilePlaybackIsPaused() {
    var engine = engine()
    engine.observe(playback(at: 11, isPlaying: false, observedAt: t0 + 11))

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
    var engine = LyricsEngine()
    engine.setLyrics(song, forTrack: "song")
    #expect(engine.frame(at: t0).content.currentLine == .placeholder)

    // Playing from the top.
    engine.observe(playback(at: 0, isPlaying: true, observedAt: t0))
    #expect(engine.frame(at: t0 + 10.5).content.currentLine == .lyric("first"))

    // Five seconds later Spotify reports 0:21: the listener dragged forward.
    engine.observe(playback(at: 21, isPlaying: true, observedAt: t0 + 15))
    #expect(engine.frame(at: t0 + 15).content.currentLine == .lyric("third"))

    // Dragged back to 0:12, then paused there.
    engine.observe(playback(at: 12, isPlaying: false, observedAt: t0 + 20))
    #expect(engine.frame(at: t0 + 300).content.currentLine == .lyric("first"))

    // Resumed five minutes later from the same spot.
    engine.observe(playback(at: 12, isPlaying: true, observedAt: t0 + 320))
    #expect(engine.frame(at: t0 + 321).content.currentLine == .lyric("first"))
    #expect(engine.frame(at: t0 + 322).content.currentLine == .lyric("second"))
    #expect(engine.frame(at: t0 + 322).nextChange == t0 + 328)
}

// MARK: - 校准

@Test func dimsAndHoldsTheCurrentLineWhilePaused() {
    var engine = engine()
    engine.observe(playback(at: 15, isPlaying: false, observedAt: t0 + 15))

    // Still paused an hour later: same line, still dimmed, nothing scheduled.
    let frame = engine.frame(at: t0 + 3600)

    #expect(frame.content.currentLine == .lyric("second"))
    #expect(frame.content.nextLine == .lyric("third"))
    #expect(frame.content.isDimmed)
    #expect(frame.nextChange == nil)
}

@Test func isNotDimmedWhilePlaying() {
    #expect(!engine().frame(at: t0 + 11).content.isDimmed)
}

@Test func restoresBrightnessAndCarriesOnAfterResuming() {
    var engine = engine()
    engine.observe(playback(at: 15, isPlaying: false, observedAt: t0 + 15))
    engine.observe(playback(at: 15, isPlaying: true, observedAt: t0 + 600))

    let resumed = engine.frame(at: t0 + 601)
    #expect(resumed.content.currentLine == .lyric("second"))
    #expect(!resumed.content.isDimmed)
    #expect(resumed.nextChange == t0 + 605)
    #expect(engine.frame(at: t0 + 605).content.currentLine == .lyric("third"))
}

@Test func dropsThePreviousTracksLyricsAsSoonAsTheTrackChanges() {
    var engine = engine()

    engine.observe(playback(at: 11, observedAt: t0 + 12, track: "other"))

    let frame = engine.frame(at: t0 + 12)
    #expect(frame.content.currentLine == .placeholder)
    #expect(frame.content.nextLine == nil)
}

@Test func showsTheNewTracksLyricsOnceTheyArrive() {
    var engine = engine()
    engine.observe(playback(at: 1, observedAt: t0 + 12, track: "other"))

    // The lookup answers three seconds later, by which time the new track is 4 s in.
    engine.setLyrics(SyncedLyrics(lines: [
        LyricLine(start: 2, text: "other first"),
        LyricLine(start: 6, text: "other second"),
    ]), forTrack: "other")

    let frame = engine.frame(at: t0 + 15)
    #expect(frame.content.currentLine == .lyric("other first"))
    #expect(frame.content.nextLine == .lyric("other second"))
    #expect(frame.nextChange == t0 + 17)
}

@Test func ignoresLyricsThatArriveForATrackNoLongerPlaying() {
    var engine = engine()
    engine.observe(playback(at: 11, observedAt: t0 + 12, track: "other"))

    engine.setLyrics(song, forTrack: "song")

    #expect(engine.frame(at: t0 + 12).content.currentLine == .placeholder)
}

@Test func relocatesTheCurrentLineWhenPlaybackIsMoreThanASecondFromWhereItWasExpected() {
    var engine = engine()

    // Expected 0:12 at t0 + 12; Spotify says 0:13.5.
    engine.observe(playback(at: 13.5, observedAt: t0 + 12))

    #expect(engine.frame(at: t0 + 12).nextChange == t0 + 12.5)
    #expect(engine.frame(at: t0 + 12.5).content.currentLine == .lyric("second"))
}

@Test func doesNotGoBackALineWhenPlaybackIsWithinASecondOfWhereItWasExpected() {
    var engine = engine()
    #expect(engine.frame(at: t0 + 14.5).content.currentLine == .lyric("second"))

    // Spotify says 0:13.5, exactly a second behind and still on the line before: noise, not a seek.
    engine.observe(playback(at: 13.5, observedAt: t0 + 14.5))

    #expect(engine.frame(at: t0 + 14.5).content.currentLine == .lyric("second"))
    #expect(engine.frame(at: t0 + 14.5).nextChange == t0 + 20)
}

@Test func doesNotSkipAheadALineWhenPlaybackIsWithinASecondOfWhereItWasExpected() {
    var engine = engine()

    engine.observe(playback(at: 14.4, observedAt: t0 + 13.5))

    #expect(engine.frame(at: t0 + 13.5).content.currentLine == .lyric("first"))
    #expect(engine.frame(at: t0 + 14).content.currentLine == .lyric("second"))
}

@Test func goesBackALineWhenPlaybackIsJustOverASecondBehind() {
    var engine = engine()

    engine.observe(playback(at: 13.4, observedAt: t0 + 14.5))

    #expect(engine.frame(at: t0 + 14.5).content.currentLine == .lyric("first"))
}

@Test func sharpensItsTimingFromSmallDeviationsThatLeaveTheShownLineAlone() {
    var engine = engine()

    // Playback is really 0.6 s ahead of the first estimate; the line shown is the same either way.
    engine.observe(playback(at: 12.6, observedAt: t0 + 12))

    #expect(engine.frame(at: t0 + 12).content.currentLine == .lyric("first"))
    #expect(engine.frame(at: t0 + 12).nextChange == t0 + 13.4)
}

@Test func keepsAdvancingOnLocalTimeWhileNoObservationsArrive() {
    var engine = engine()
    engine.observe(playback(at: 5, observedAt: t0 + 5))

    // The network drops: no further observations. Lines still change on time.
    #expect(engine.frame(at: t0 + 9).content.currentLine == .placeholder)
    #expect(engine.frame(at: t0 + 10).content.currentLine == .lyric("first"))
    #expect(engine.frame(at: t0 + 14).content.currentLine == .lyric("second"))
    #expect(engine.frame(at: t0 + 20).content.currentLine == .lyric("third"))

    // Back online after the listener skipped back during the outage.
    engine.observe(playback(at: 10, observedAt: t0 + 25))
    #expect(engine.frame(at: t0 + 25).content.currentLine == .lyric("first"))
}

@Test func dimsThePlaceholderWhenNothingIsPlaying() {
    var engine = engine()
    engine.observe(nil)

    #expect(engine.frame(at: t0 + 11).content.isDimmed)
}

// MARK: - 占位

/// An engine following the given lines from the top at `t0`.
private func engine(
    playing lines: [LyricLine], tuning: LyricsEngine.Tuning = LyricsEngine.Tuning()
) -> LyricsEngine {
    var engine = LyricsEngine(tuning: tuning)
    engine.observe(playback(at: 0, observedAt: t0))
    engine.setLyrics(SyncedLyrics(lines: lines), forTrack: "song")
    return engine
}

@Test func showsThePlaceholderAfterTheLastLineHasBeenUpForTenSeconds() {
    // The last line starts at 20 s.
    #expect(engine().frame(at: t0 + 21).nextChange == t0 + 30)
    #expect(engine().frame(at: t0 + 29.9).content.currentLine == .lyric("third"))

    let ended = engine().frame(at: t0 + 30)
    #expect(ended.content.currentLine == .placeholder)
    #expect(ended.content.nextLine == nil)
    #expect(ended.nextChange == nil)
    #expect(engine().frame(at: t0 + 500).content.currentLine == .placeholder)
}

@Test func showsThePlaceholderDuringAnInterludeMarkedByAnEmptyLine() {
    let engine = engine(playing: [
        LyricLine(start: 10, text: "before"),
        LyricLine(start: 14, text: ""),
        LyricLine(start: 18, text: "after"),
    ])

    // The 下一行 skips the interlude: it is the next thing to be sung.
    #expect(engine.frame(at: t0 + 11).content.nextLine == .lyric("after"))
    #expect(engine.frame(at: t0 + 11).nextChange == t0 + 14)

    let interlude = engine.frame(at: t0 + 15)
    #expect(interlude.content.currentLine == .placeholder)
    #expect(interlude.content.nextLine == .lyric("after"))
    #expect(interlude.nextChange == t0 + 18)
    #expect(engine.frame(at: t0 + 18).content.currentLine == .lyric("after"))
}

@Test func showsOnlyThePlaceholderAfterATrailingEmptyLine() {
    let engine = engine(playing: [LyricLine(start: 10, text: "only"), LyricLine(start: 14, text: "")])

    #expect(engine.frame(at: t0 + 11).content.nextLine == nil)
    let frame = engine.frame(at: t0 + 14)
    #expect(frame.content.currentLine == .placeholder)
    #expect(frame.content.nextLine == nil)
    #expect(frame.nextChange == nil)
}

@Test func replacesALineWithThePlaceholderWhenTheNextOneIsFarOff() {
    // 20 s between the lines: ten showing the line, then at least ten more to wait.
    let engine = engine(playing: [LyricLine(start: 10, text: "before"), LyricLine(start: 30, text: "after")])

    #expect(engine.frame(at: t0 + 19.9).content.currentLine == .lyric("before"))
    #expect(engine.frame(at: t0 + 19.9).nextChange == t0 + 20)

    let gap = engine.frame(at: t0 + 20)
    #expect(gap.content.currentLine == .placeholder)
    #expect(gap.content.nextLine == .lyric("after"))
    #expect(gap.nextChange == t0 + 30)

    // It does not come back as the next line approaches.
    #expect(engine.frame(at: t0 + 25).content.currentLine == .placeholder)
    #expect(engine.frame(at: t0 + 30).content.currentLine == .lyric("after"))
}

@Test func keepsALineUpWhenTheNextOneIsJustUnderTheLongGap() {
    let engine = engine(playing: [LyricLine(start: 10, text: "before"), LyricLine(start: 29.9, text: "after")])

    #expect(engine.frame(at: t0 + 20).content.currentLine == .lyric("before"))
    #expect(engine.frame(at: t0 + 29).content.currentLine == .lyric("before"))
    #expect(engine.frame(at: t0 + 11).nextChange == t0 + 29.9)
}

@Test func usesTheInterludeThresholdsItIsGiven() {
    var tuning = LyricsEngine.Tuning()
    tuning.lineLinger = 4
    tuning.interludeLeadTime = 3
    let lines = [LyricLine(start: 10, text: "before"), LyricLine(start: 17, text: "after")]

    // A 7 s gap is long under these thresholds, and not under the defaults.
    #expect(engine(playing: lines, tuning: tuning).frame(at: t0 + 14).content.currentLine == .placeholder)
    #expect(engine(playing: lines).frame(at: t0 + 14).content.currentLine == .lyric("before"))
}

@Test func showsThePlaceholderForSomethingThatIsNotMusic() {
    var engine = engine()

    // A podcast or advert: Spotify reports playback but no track.
    engine.observe(playback(at: 11, observedAt: t0 + 12, track: nil))

    let frame = engine.frame(at: t0 + 12)
    #expect(frame.content.currentLine == .placeholder)
    #expect(frame.content.nextLine == nil)
    #expect(!frame.content.isDimmed)
    #expect(frame.nextChange == nil)
}

// MARK: - Nothing playing

@Test func keepsThePausedLineWhenSpotifyThenReportsNothingPlaying() {
    var engine = engine()
    engine.observe(playback(at: 15, isPlaying: false, observedAt: t0 + 15))

    // A few seconds into a pause Spotify stops reporting the track at all.
    engine.observeNothingPlaying(at: t0 + 21)

    let frame = engine.frame(at: t0 + 600)
    #expect(frame.content.currentLine == .lyric("second"))
    #expect(frame.content.nextLine == .lyric("third"))
    #expect(frame.content.isDimmed)
    #expect(frame.nextChange == nil)
}

@Test func holdsTheLineItHadReachedWhenPlaybackDisappearsWithoutAPause() {
    var engine = engine()

    engine.observeNothingPlaying(at: t0 + 11)

    let frame = engine.frame(at: t0 + 600)
    #expect(frame.content.currentLine == .lyric("first"))
    #expect(frame.content.isDimmed)
    #expect(frame.nextChange == nil)
}

@Test func carriesOnWhenTheSameTrackResumesAfterNothingWasPlaying() {
    var engine = engine()
    engine.observe(playback(at: 15, isPlaying: false, observedAt: t0 + 15))
    engine.observeNothingPlaying(at: t0 + 21)

    engine.observe(playback(at: 15, observedAt: t0 + 100))

    let frame = engine.frame(at: t0 + 101)
    #expect(frame.content.currentLine == .lyric("second"))
    #expect(!frame.content.isDimmed)
    #expect(frame.nextChange == t0 + 105)
}

@Test func showsTheDimmedPlaceholderWhenNothingHasPlayedYet() {
    var engine = LyricsEngine()

    engine.observeNothingPlaying(at: t0)

    #expect(engine.frame(at: t0 + 1).content.currentLine == .placeholder)
    #expect(engine.frame(at: t0 + 1).content.isDimmed)
}

// MARK: - Drift

@Test func reportsHowFarAnObservationIsFromWhereItExpectedPlayback() {
    let engine = engine()

    #expect(engine.drift(of: playback(at: 12.5, observedAt: t0 + 12)) == 0.5)
    #expect(engine.drift(of: playback(at: 9, observedAt: t0 + 12)) == -3)
}

@Test func hasNoDriftToReportAcrossATrackChangeOrAPause() {
    let engine = engine()

    #expect(engine.drift(of: playback(at: 1, observedAt: t0 + 12, track: "other")) == nil)
    #expect(engine.drift(of: playback(at: 12, isPlaying: false, observedAt: t0 + 12)) == nil)
    #expect(LyricsEngine().drift(of: playback(at: 12, observedAt: t0 + 12)) == nil)
}
