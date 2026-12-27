import Foundation
import Testing
import LyricsCore

// MARK: - Reading the playback state Spotify returns

private let playingTrack = Data("""
{
  "timestamp": 1700000000000,
  "progress_ms": 43250,
  "is_playing": true,
  "currently_playing_type": "track",
  "item": {
    "id": "abc123",
    "name": "Example Song",
    "duration_ms": 215000,
    "album": { "name": "Example Album" },
    "artists": [ { "name": "First Artist" }, { "name": "Second Artist" } ]
  }
}
""".utf8)

@Test func readsTheTrackAndPositionFromAPlayingResponse() throws {
    let state = try #require(try SpotifyPlayback.decode(playingTrack))

    #expect(state.track == Track(
        id: "abc123", name: "Example Song", artists: ["First Artist", "Second Artist"],
        album: "Example Album", duration: 215))
    #expect(state.position == 43.25)
    #expect(state.isPlaying)
}

@Test func treatsAPodcastEpisodeAsPlaybackWithoutATrack() throws {
    let episode = Data("""
    { "progress_ms": 1000, "is_playing": true, "currently_playing_type": "episode", "item": null }
    """.utf8)

    let state = try #require(try SpotifyPlayback.decode(episode))

    #expect(state.track == nil)
    #expect(state.isPlaying)
}

@Test func treatsAnEmptyResponseAsNothingPlaying() throws {
    #expect(try SpotifyPlayback.decode(Data()) == nil)
}

// MARK: - Signing in

@Test func derivesTheCodeChallengeFromTheVerifier() {
    // Worked example from RFC 7636, appendix B.
    #expect(PKCE.challenge(forVerifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
}

// MARK: - Pacing requests

@Test func asksAgainAfterFiveSecondsNormally() {
    #expect(PollPacing.delay(after: .answered) == 5)
    #expect(PollPacing.delay(after: .failed) == 5)
}

@Test func waitsAsLongAsSpotifyAsksWhenRateLimited() {
    #expect(PollPacing.delay(after: .rateLimited(retryAfter: 30)) == 30)
    #expect(PollPacing.delay(after: .rateLimited(retryAfter: 1)) == 5)
    #expect(PollPacing.delay(after: .rateLimited(retryAfter: nil)) == 30)
}

@Test func treatsAFileFromTheListenersDeviceAsNotATrackItCanLookUp() throws {
    let localFile = Data("""
    {
      "progress_ms": 5000, "is_playing": true, "currently_playing_type": "track",
      "item": {
        "id": null, "name": "Home Recording", "duration_ms": 100000,
        "album": { "name": "" }, "artists": [ { "name": "Someone" } ]
      }
    }
    """.utf8)

    let state = try #require(try SpotifyPlayback.decode(localFile))

    #expect(state.track == nil)
    #expect(state.position == 5)
    #expect(state.isPlaying)
}
