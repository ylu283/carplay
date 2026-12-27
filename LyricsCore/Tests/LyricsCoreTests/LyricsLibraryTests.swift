import Foundation
import Testing
import LyricsCore

private let track = Track(id: "track1", name: "Song", artists: ["Artist"], album: "Album", duration: 200)
private let lyrics = SyncedLyrics(lines: [LyricLine(start: 1.5, text: "海阔天空"), LyricLine(start: 4, text: "")])
private let day: TimeInterval = 24 * 60 * 60
private let t0 = Date(timeIntervalSince1970: 3_000_000)

/// A lyrics service that gives a fixed answer and counts how often it is asked.
private final class Service {
    var answer: LyricsAnswer
    private(set) var requests = 0

    init(answering answer: LyricsAnswer) {
        self.answer = answer
    }

    func ask(_ library: LyricsLibrary, at now: Date) async -> LyricsAnswer {
        await library.lyrics(for: track, now: now) { _ in
            self.requests += 1
            return self.answer
        }
    }
}

/// A library keeping its lyrics in a fresh, empty folder.
private func emptyLibrary() -> (LyricsLibrary, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    return (LyricsLibrary(directory: folder), folder)
}

@Test func doesNotAskTheServiceAgainForATrackItHasLyricsFor() async {
    let (library, _) = emptyLibrary()
    let service = Service(answering: .found(lyrics))

    #expect(await service.ask(library, at: t0) == .found(lyrics))
    #expect(await service.ask(library, at: t0 + 400 * day) == .found(lyrics))

    #expect(service.requests == 1)
}

@Test func keepsLyricsAcrossLaunchesOfTheApp() async {
    let (library, folder) = emptyLibrary()
    let service = Service(answering: .found(lyrics))
    _ = await service.ask(library, at: t0)

    #expect(await service.ask(LyricsLibrary(directory: folder), at: t0 + day) == .found(lyrics))
    #expect(service.requests == 1)
}

@Test func doesNotAskAgainWithinSevenDaysOfFindingNoLyrics() async {
    let (library, folder) = emptyLibrary()
    let service = Service(answering: .noSyncedLyrics)
    _ = await service.ask(library, at: t0)

    #expect(await service.ask(library, at: t0 + 7 * day - 1) == .noSyncedLyrics)
    #expect(await service.ask(LyricsLibrary(directory: folder), at: t0 + day) == .noSyncedLyrics)
    #expect(service.requests == 1)
}

@Test func asksAgainSevenDaysAfterFindingNoLyrics() async {
    let (library, _) = emptyLibrary()
    let service = Service(answering: .noSyncedLyrics)
    _ = await service.ask(library, at: t0)

    // The service has since gained lyrics for the track.
    service.answer = .found(lyrics)
    #expect(await service.ask(library, at: t0 + 7 * day) == .found(lyrics))
    #expect(service.requests == 2)

    // And from then on they are kept.
    #expect(await service.ask(library, at: t0 + 8 * day) == .found(lyrics))
    #expect(service.requests == 2)
}

@Test func countsTheSevenDaysFromTheLatestTimeNoLyricsWereFound() async {
    let (library, _) = emptyLibrary()
    let service = Service(answering: .noSyncedLyrics)
    _ = await service.ask(library, at: t0)
    _ = await service.ask(library, at: t0 + 7 * day)

    _ = await service.ask(library, at: t0 + 13 * day)

    #expect(service.requests == 2)
}

@Test func asksAgainRightAwayAfterTheServiceCouldNotBeReached() async {
    let (library, _) = emptyLibrary()
    let service = Service(answering: .failed)

    #expect(await service.ask(library, at: t0) == .failed)
    service.answer = .found(lyrics)
    #expect(await service.ask(library, at: t0 + 1) == .found(lyrics))
    #expect(service.requests == 2)
}

@Test func keepsEachTracksLyricsApart() async {
    let (library, _) = emptyLibrary()
    _ = await library.lyrics(for: track, now: t0) { _ in .found(lyrics) }
    let other = Track(id: "track2", name: "Other", artists: ["Artist"], album: "Album", duration: 180)
    var asked = false

    let answer = await library.lyrics(for: other, now: t0) { _ in
        asked = true
        return .noSyncedLyrics
    }

    #expect(asked)
    #expect(answer == .noSyncedLyrics)
}
