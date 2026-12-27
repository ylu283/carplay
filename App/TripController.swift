import Foundation
import LyricsCore
import UIKit

/// Runs a 行程: keeps the app alive and keeps the 歌词卡片 showing the right lines.
@MainActor
final class TripController: ObservableObject {
    static let shared = TripController()

    @Published private(set) var inTrip = false
    /// The most recent thing that went wrong in this 行程, kept after it clears up so it can be reported.
    @Published private(set) var lastError: Problem?
    /// The track Spotify is playing, as "name – artist"; nil when it is not playing music.
    @Published private(set) var trackTitle: String?
    @Published private(set) var lyricsStatus = LyricsStatus.noTrack

    struct Problem: Equatable {
        let message: String
        let occurredAt: Date
    }

    /// Whether the track being played has 同步歌词.
    enum LyricsStatus {
        case noTrack
        case looking
        case found
        case noSyncedLyrics
        /// The lyrics service could not be reached.
        case unavailable
    }

    let spotify = SpotifyAuth()
    let keepAlive = KeepAlive()
    let log = TripLog()

    private lazy var playbackSource = SpotifyPlaybackSource(auth: spotify)
    private let lyricsSource = LyricsSource()
    /// Lyrics already looked up, kept in the app's own storage on the phone.
    /// The folder name carries a number that goes up when the way lyrics are chosen changes, so that
    /// lyrics chosen the old way are looked up afresh.
    private let lyricsLibrary: LyricsLibrary = {
        let storage = URL.applicationSupportDirectory
        try? FileManager.default.removeItem(at: storage.appendingPathComponent("Lyrics", isDirectory: true))
        return LyricsLibrary(directory: storage.appendingPathComponent("Lyrics-2", isDirectory: true))
    }()
    private let presenter = CardPresenter()
    private var engine = LyricsEngine()
    private var shownContent: CardContent?
    private var polling: Task<Void, Never>?
    private var lineChange: Task<Void, Never>?
    private var lyricsLookup: Task<Void, Never>?
    /// The track whose lyrics the engine holds or is waiting for.
    private var currentTrackID: String?
    /// When a lookup that failed may be tried again.
    private var lyricsRetryAt: Date?
    /// How many more times a failed lookup for the current track will be retried.
    private var lyricsRetriesLeft = 0
    private let lyricsRetryDelay: TimeInterval = 20
    private let lyricsRetryLimit = 3
    private var cardEndWatch: Task<Void, Never>?
    private var isStarting = false
    /// What the last poll of Spotify came back with, so only changes are logged.
    private var lastPollOutcome: String?
    /// Identifies the latest `refreshCard` call, so an older one that was mid-flight stands down.
    private var refreshGeneration = 0

    /// What asked for a 行程 to start or stop, for the log.
    enum Trigger: String {
        case app
        case shortcut
    }

    func start(from trigger: Trigger = .app) async {
        guard !inTrip, !isStarting else {
            log.record("start from \(trigger.rawValue) ignored: already in a trip")
            return
        }
        isStarting = true
        defer { isStarting = false }

        engine = LyricsEngine()
        currentTrackID = nil
        lyricsRetryAt = nil
        let content = engine.frame(at: Date()).content
        do {
            try await presenter.start(showing: content)
        } catch {
            log.record("start from \(trigger.rawValue) failed, \(circumstances)")
            report("无法启动歌词卡片：\(error.localizedDescription)")
            return
        }
        shownContent = content
        lastError = nil
        lastPollOutcome = nil
        inTrip = true
        log.beginTrip()
        log.record("started from \(trigger.rawValue), \(circumstances)")
        keepAlive.onEvent = { [weak self] in self?.log.record($0) }
        keepAlive.start()

        // The card cannot be restarted from the background, so if it is dismissed the 行程 is over.
        cardEndWatch = Task { [weak self] in
            await self?.presenter.waitUntilEnded()
            guard !Task.isCancelled else { return }
            self?.log.record("card ended outside the app")
            await self?.stop()
        }

        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let delay = await self.pollPlayback()
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    /// Where the app is and what it is allowed, at the moment a 行程 starts: what decides whether it can.
    private var circumstances: String {
        let state: String
        switch UIApplication.shared.applicationState {
        case .active: state = "foreground"
        case .inactive: state = "inactive"
        case .background: state = "background"
        @unknown default: state = "unknown"
        }
        return "app \(state), location permission \(keepAlive.permission)"
    }

    func stop(from trigger: Trigger = .app) async {
        if inTrip { log.record("trip stop from \(trigger.rawValue)") }
        inTrip = false
        trackTitle = nil
        lyricsStatus = .noTrack
        for task in [cardEndWatch, polling, lineChange, lyricsLookup] { task?.cancel() }
        lyricsLookup = nil
        cardEndWatch = nil
        polling = nil
        lineChange = nil
        await presenter.endAll()
        keepAlive.stop()
    }

    /// Clears a 歌词卡片 left on screen by an earlier launch that no longer has a 行程 behind it.
    func endLeftoverCard() async {
        guard !inTrip, !isStarting else { return }
        await presenter.endAll()
    }

    /// Asks Spotify where playback is and returns how long to wait before asking again.
    private func pollPlayback() async -> TimeInterval {
        switch await playbackSource.fetch() {
        case .playback(let playback, let measuredAt):
            // 校准: the engine re-locates the 当前行 when this differs from what it expected.
            if let playback {
                let observation = PlaybackObservation(
                    trackID: playback.track?.id, position: playback.position, isPlaying: playback.isPlaying,
                    observedAt: measuredAt)
                // Noted for diagnosis: how far Spotify's position is from where the card thought it was.
                if playback.isPlaying, let drift = engine.drift(of: observation), abs(drift) >= 0.3 {
                    log.record(String(format: "position %.1fs, %+.1fs from expected", playback.position, drift))
                }
                engine.observe(observation)
                followTrack(playback.track)
            } else {
                // Spotify stops reporting a paused track after a few seconds: hold the line, keep the track.
                engine.observeNothingPlaying(at: measuredAt)
            }
            notePoll(playback.map { $0.isPlaying ? "playing" : "paused" } ?? "nothing playing", problem: nil)
            await refreshCard()
            return PollPacing.delay(after: .answered)
        case .rateLimited(let retryAfter):
            // Keep showing lines from the last known position while waiting.
            let delay = PollPacing.delay(after: .rateLimited(retryAfter: retryAfter))
            notePoll("rate limited", problem: "Spotify 限制了请求频率，\(Int(delay)) 秒后重试。")
            return delay
        case .signedOut:
            engine.observe(nil)
            notePoll("signed out", problem: "需要登录 Spotify。")
            followTrack(nil)
            await refreshCard()
            return PollPacing.delay(after: .failed)
        case .failed:
            notePoll("failed", problem: "无法从 Spotify 取得播放状态。")
            return PollPacing.delay(after: .failed)
        }
    }

    /// Logs what a poll came back with, and reports its problem, whenever that differs from the poll before.
    private func notePoll(_ outcome: String, problem: String?) {
        guard outcome != lastPollOutcome else { return }
        lastPollOutcome = outcome
        log.record("spotify: \(outcome)")
        if let problem { report(problem) }
    }

    private func report(_ message: String) {
        lastError = Problem(message: message, occurredAt: Date())
        log.record("problem: \(message)")
    }

    /// Makes sure the engine holds, or is fetching, the 同步歌词 of the track now playing.
    private func followTrack(_ track: Track?) {
        if track?.id != currentTrackID {
            currentTrackID = track?.id
            trackTitle = track.map { "\($0.name) – \($0.artists.joined(separator: ", "))" }
            lyricsStatus = track == nil ? .noTrack : .looking
            log.record("track: \(trackTitle ?? "none")")
            lyricsRetryAt = nil
            lyricsRetriesLeft = lyricsRetryLimit
            lyricsLookup?.cancel()
            lyricsLookup = nil
            // Until its lyrics arrive the engine shows the 占位, not the previous track's lines.
            if let track { lookUpLyrics(for: track) }
        } else if let track, let retryAt = lyricsRetryAt, retryAt <= Date(), lyricsLookup == nil {
            lookUpLyrics(for: track)
        }
    }

    private func lookUpLyrics(for track: Track) {
        lyricsRetryAt = nil
        lyricsLookup = Task { [weak self] in
            guard let self else { return }
            let source = self.lyricsSource
            let answer = await self.lyricsLibrary.lyrics(for: track, now: Date()) { await source.lyrics(for: $0) }
            guard !Task.isCancelled, self.inTrip, self.currentTrackID == track.id else { return }
            self.lyricsLookup = nil
            switch answer {
            case .found(let lyrics):
                self.lyricsStatus = .found
                self.log.record("lyrics: found, \(lyrics.lines.count) lines")
                self.engine.setLyrics(lyrics, forTrack: track.id)
                await self.refreshCard()
            case .noSyncedLyrics:
                self.lyricsStatus = .noSyncedLyrics
                self.log.record("lyrics: none")
            case .failed:
                self.lyricsStatus = .unavailable
                self.report("歌词服务连不上，没能查询「\(track.name)」的歌词。")
                guard self.lyricsRetriesLeft > 0 else { break }
                self.lyricsRetriesLeft -= 1
                self.lyricsRetryAt = Date().addingTimeInterval(self.lyricsRetryDelay)
            }
        }
    }

    /// Shows what the card should show now and arranges to come back when that next changes.
    private func refreshCard() async {
        guard inTrip else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        let frame = engine.frame(at: Date())
        if frame.content != shownContent {
            shownContent = frame.content
            await presenter.show(frame.content)
            log.recordCardUpdate()
            // The 行程 may have ended, or a newer refresh taken over, while the card was updating.
            guard inTrip, generation == refreshGeneration else { return }
        }
        lineChange?.cancel()
        guard let nextChange = frame.nextChange else { return }
        lineChange = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.05, nextChange.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            await self?.refreshCard()
        }
    }
}
