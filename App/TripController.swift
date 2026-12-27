import Foundation
import LyricsCore

/// Runs a 行程: keeps the app alive and keeps the 歌词卡片 showing the right lines.
@MainActor
final class TripController: ObservableObject {
    static let shared = TripController()

    @Published private(set) var inTrip = false
    @Published private(set) var lastError: String?

    private let presenter = CardPresenter()
    private let keepAlive = KeepAlive()
    private var loop: Task<Void, Never>?

    /// Seconds the built-in sample rests on its last line before starting over.
    private let sampleRestartDelay: TimeInterval = 5

    func start() async {
        guard !inTrip else { return }
        var engine = Self.sampleEngine(startingAt: Date())
        do {
            try await presenter.start(showing: engine.frame(at: Date()).content)
        } catch {
            lastError = "无法启动歌词卡片：\(error.localizedDescription)"
            return
        }
        lastError = nil
        inTrip = true
        keepAlive.start()

        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let frame = engine.frame(at: Date())
                await self.presenter.show(frame.content)
                let wake: Date
                if let nextChange = frame.nextChange {
                    wake = nextChange
                } else {
                    // Simulated playback only: loop the sample so the card keeps moving.
                    wake = Date().addingTimeInterval(self.sampleRestartDelay)
                    engine = Self.sampleEngine(startingAt: wake)
                }
                try? await Task.sleep(for: .seconds(max(0.05, wake.timeIntervalSinceNow)))
            }
        }
    }

    func stop() async {
        loop?.cancel()
        loop = nil
        await presenter.end()
        keepAlive.stop()
        inTrip = false
    }

    private static func sampleEngine(startingAt start: Date) -> LyricsEngine {
        LyricsEngine(
            lyrics: SampleLyrics.song,
            observation: PlaybackObservation(position: 0, observedAt: start))
    }
}
