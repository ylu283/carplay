import Foundation
import Testing
import LyricsCore

// MARK: - Reading a lyrics time axis

@Test func readsTimedLinesInOrder() {
    let lyrics = LRC.parse("""
    [00:12.50]first line
    [01:05.07] second line
    """)

    #expect(lyrics.lines == [
        LyricLine(start: 12.5, text: "first line"),
        LyricLine(start: 65.07, text: "second line"),
    ])
}

@Test func repeatsALineForEachOfItsTimeTags() {
    let lyrics = LRC.parse("[00:10.00][00:30.00]chorus\n[00:20.00]verse")

    #expect(lyrics.lines == [
        LyricLine(start: 10, text: "chorus"),
        LyricLine(start: 20, text: "verse"),
        LyricLine(start: 30, text: "chorus"),
    ])
}

@Test func keepsTimedLinesThatHaveNoText() {
    let lyrics = LRC.parse("[00:10.00]sung\n[00:14.00]\n[00:40.00]sung again")

    #expect(lyrics.lines.map(\.text) == ["sung", "", "sung again"])
}

@Test func skipsLinesThatAreNotTimedLyrics() {
    let lyrics = LRC.parse("""
    [ar:Some Artist]
    [length:03:35]
    no time tag here
    [xx:yy.zz]broken tag
    [00:07]whole seconds
    [02:03.456]milliseconds
    """)

    #expect(lyrics.lines == [
        LyricLine(start: 7, text: "whole seconds"),
        LyricLine(start: 123.456, text: "milliseconds"),
    ])
}

// MARK: - Deciding whether found lyrics belong to the track

private let track = Track(id: "t1", name: "Song", artists: ["Singer", "Guest"], album: "Album", duration: 200)

private func record(duration: Double, synced: String? = "[00:01.00]la") -> String {
    let syncedJSON = synced.map { "\"\($0)\"" } ?? "null"
    return "{\"id\":1,\"trackName\":\"Song\",\"artistName\":\"Singer\",\"albumName\":\"Album\","
        + "\"duration\":\(duration),\"instrumental\":false,\"plainLyrics\":\"la\",\"syncedLyrics\":\(syncedJSON)}"
}

@Test func acceptsLyricsWhoseLengthIsWithinTwoSecondsOfTheTrack() throws {
    #expect(try LRCLIB.lyrics(fromRecord: Data(record(duration: 202).utf8), for: track)
        == SyncedLyrics(lines: [LyricLine(start: 1, text: "la")]))
    #expect(try LRCLIB.lyrics(fromRecord: Data(record(duration: 198).utf8), for: track) != nil)
}

@Test func rejectsLyricsWhoseLengthDiffersByMoreThanTwoSeconds() throws {
    #expect(try LRCLIB.lyrics(fromRecord: Data(record(duration: 202.5).utf8), for: track) == nil)
    #expect(try LRCLIB.lyrics(fromRecord: Data(record(duration: 197).utf8), for: track) == nil)
}

@Test func hasNoSyncedLyricsWhenTheRecordOnlyHasPlainText() throws {
    #expect(try LRCLIB.lyrics(fromRecord: Data(record(duration: 200, synced: nil).utf8), for: track) == nil)
}

@Test func picksTheFirstSearchResultThatFitsTheTrack() throws {
    let results = "[\(record(duration: 240, synced: "[00:01.00]live version")),"
        + "\(record(duration: 200, synced: nil)),"
        + "\(record(duration: 201, synced: "[00:02.00]studio version"))]"

    #expect(try LRCLIB.lyrics(fromSearchResults: Data(results.utf8), for: track)
        == SyncedLyrics(lines: [LyricLine(start: 2, text: "studio version")]))
}

// MARK: - Asking for lyrics

@Test func asksForTheTrackByNameFirstArtistAlbumAndWholeSeconds() throws {
    let odd = Track(id: "t2", name: "Tom & Jerry?", artists: ["A/B", "C"], album: "海阔天空", duration: 199.6)

    let items = try #require(URLComponents(url: LRCLIB.exactMatchURL(for: odd), resolvingAgainstBaseURL: false)?.queryItems)

    #expect(LRCLIB.exactMatchURL(for: odd).absoluteString.hasPrefix("https://lrclib.net/api/get?"))
    #expect(items == [
        URLQueryItem(name: "track_name", value: "Tom & Jerry?"),
        URLQueryItem(name: "artist_name", value: "A/B"),
        URLQueryItem(name: "album_name", value: "海阔天空"),
        URLQueryItem(name: "duration", value: "200"),
    ])
}

// MARK: - Engine with lyrics arriving later

@Test func showsLyricsOnceTheyAreLoadedForTheTrack() {
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    var engine = LyricsEngine()
    engine.observe(PlaybackObservation(trackID: "t", position: 0, isPlaying: true, observedAt: t0))
    #expect(engine.frame(at: t0 + 5).content.currentLine == .placeholder)

    engine.setLyrics(SyncedLyrics(lines: [LyricLine(start: 2, text: "hello"), LyricLine(start: 9, text: "again")]), forTrack: "t")

    #expect(engine.frame(at: t0 + 5).content.currentLine == .lyric("hello"))
    #expect(engine.frame(at: t0 + 5).nextChange == t0 + 9)

    engine.setLyrics(nil, forTrack: "t")
    #expect(engine.frame(at: t0 + 5).content.currentLine == .placeholder)
}

// MARK: - Found in review

@Test func readsTimeTagsSeparatedBySpaces() {
    #expect(LRC.parse("[00:10.00] [00:30.00] chorus").lines == [
        LyricLine(start: 10, text: "chorus"),
        LyricLine(start: 30, text: "chorus"),
    ])
}

@Test func readsTheFirstLineOfAFileThatStartsWithAByteOrderMark() {
    #expect(LRC.parse("\u{FEFF}[00:01.00]first").lines == [LyricLine(start: 1, text: "first")])
}

@Test func readsATimeTagThatUsesAColonBeforeTheFraction() {
    #expect(LRC.parse("[00:12:34]line").lines == [LyricLine(start: 12.34, text: "line")])
}

@Test func dropsWordLevelTimeTagsFromTheText() {
    #expect(LRC.parse("[00:05.00]<00:05.00>Look <00:05.40>at <00:05.80>the stars").lines
        == [LyricLine(start: 5, text: "Look at the stars")])
}

@Test func encodesAPlusSignInNamesSoItIsNotReadAsASpace() {
    let plus = Track(id: "t3", name: "1+1", artists: ["A+B"], album: "+", duration: 100)

    #expect(LRCLIB.exactMatchURL(for: plus).absoluteString
        == "https://lrclib.net/api/get?track_name=1%2B1&artist_name=A%2BB&album_name=%2B&duration=100")
    #expect(LRCLIB.searchURL(for: plus).absoluteString
        == "https://lrclib.net/api/search?track_name=1%2B1&artist_name=A%2BB")
}

@Test func skipsSearchResultsThatAreMissingDetails() throws {
    let results = "[{\"id\":7,\"duration\":null,\"syncedLyrics\":\"[00:01.00]no length\"},"
        + "{\"id\":8},"
        + "\(record(duration: 200, synced: "[00:03.00]complete"))]"

    #expect(try LRCLIB.lyrics(fromSearchResults: Data(results.utf8), for: track)
        == SyncedLyrics(lines: [LyricLine(start: 3, text: "complete")]))
}

// MARK: - Finding lyrics when the names do not line up

@Test func searchesByTitleWithoutTheVersionSuffixSpotifyAdds() {
    let remaster = Track(id: "t4", name: "Sverige - Remastered 2011", artists: ["Kent"], album: "Box", duration: 182)
    let featuring = Track(id: "t5", name: "Song (feat. Guest)", artists: ["Singer"], album: "Album", duration: 200)
    let fullWidth = Track(id: "t6", name: "后来（电影主题曲）", artists: ["Rene Liu"], album: "我等你", duration: 341)

    #expect(LRCLIB.searchURL(for: remaster).absoluteString
        == "https://lrclib.net/api/search?track_name=Sverige&artist_name=Kent")
    #expect(LRCLIB.searchURL(for: featuring).absoluteString
        == "https://lrclib.net/api/search?track_name=Song&artist_name=Singer")
    #expect(URLComponents(url: LRCLIB.searchURL(for: fullWidth), resolvingAgainstBaseURL: false)?
        .queryItems?.first?.value == "后来")
}

@Test func keepsATitleThatIsNothingButItsSuffix() {
    let odd = Track(id: "t7", name: "(Intro)", artists: ["Singer"], album: "Album", duration: 60)

    #expect(URLComponents(url: LRCLIB.searchURL(for: odd), resolvingAgainstBaseURL: false)?
        .queryItems?.first?.value == "(Intro)")
}

@Test func canSearchByTitleAloneForWhenTheArtistIsWrittenDifferently() {
    // Spotify romanises some artist names ("Rene Liu") that the lyrics service stores natively.
    let romanised = Track(id: "t8", name: "后来", artists: ["Rene Liu"], album: "我等你", duration: 341)

    let items = URLComponents(url: LRCLIB.titleOnlySearchURL(for: romanised), resolvingAgainstBaseURL: false)?.queryItems

    #expect(items == [URLQueryItem(name: "track_name", value: "后来")])
}

// MARK: - Lyrics chopped into fragments

/// A chorus as some records have it: every phrase its own line, each gone in about a second.
private let fragments = "[00:10.00]Steam rolled hair\\n[00:11.30]look into the glare\\n[00:12.50]and pop it, brother\\n"
    + "[00:13.50]Slick like 007\\n[00:14.80]man\\n[00:15.10]you fly like rockets\\n[00:17.00]"
/// The same chorus a line at a time.
private let wholeLines = "[00:10.00]Steam rolled hair, look into the glare and pop it, brother\\n"
    + "[00:13.50]Slick like 007, man, you fly like rockets\\n[00:17.00]"

@Test func recognisesLyricsChoppedIntoFragments() throws {
    let chopped = try #require(try LRCLIB.lyrics(fromRecord: Data(record(duration: 200, synced: fragments).utf8), for: track))
    let whole = try #require(try LRCLIB.lyrics(fromRecord: Data(record(duration: 200, synced: wholeLines).utf8), for: track))

    #expect(chopped.isFragmented)
    #expect(!whole.isFragmented)
}

@Test func doesNotCallLyricsFragmentedForTheOddShortLine() {
    // One quick interjection among ordinary lines, as real songs have.
    let lyrics = SyncedLyrics(lines: [
        LyricLine(start: 10, text: "one"), LyricLine(start: 13, text: "two"), LyricLine(start: 16, text: "are you"),
        LyricLine(start: 17, text: "three"), LyricLine(start: 20, text: "four"), LyricLine(start: 23, text: "five"),
        LyricLine(start: 26, text: "six"),
    ])

    #expect(!lyrics.isFragmented)
}

@Test func picksTheSearchResultLeastChoppedIntoFragments() throws {
    let results = "[\(record(duration: 200, synced: fragments)),"
        + "\(record(duration: 240, synced: "[00:01.00]another recording\\n[00:09.00]")),"
        + "\(record(duration: 200, synced: wholeLines))]"

    let picked = try LRCLIB.leastFragmentedLyrics(fromSearchResults: Data(results.utf8), for: track)

    #expect(picked?.lines.first?.text == "Steam rolled hair, look into the glare and pop it, brother")
}

@Test func picksTheEarlierSearchResultWhenNoneIsMoreFragmented() throws {
    let results = "[\(record(duration: 200, synced: "[00:01.00]first\\n[00:05.00]")),"
        + "\(record(duration: 200, synced: "[00:01.00]second\\n[00:05.00]"))]"

    let picked = try LRCLIB.leastFragmentedLyrics(fromSearchResults: Data(results.utf8), for: track)

    #expect(picked?.lines.first?.text == "first")
}
