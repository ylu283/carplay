// PROTOTYPE — throwaway. Fake lyrics on a timer, background location keep-alive,
// and a timestamp log so gaps can be read after a drive.
import ActivityKit
import CoreLocation
import Foundation
import UIKit

@MainActor
final class SpikeEngine: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = SpikeEngine()

    /// Seconds between card updates. Real lyrics change every 3–5 s.
    let interval: TimeInterval = 4

    @Published var running = false
    @Published var tickCount = 0
    @Published var maxGap: TimeInterval = 0
    @Published var longGaps = 0
    @Published var startedAt: Date?
    @Published var lastResult = "—"
    @Published var logLines: [String] = []
    @Published var restartArmed = false

    let logURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PROTOTYPE-log.txt")

    private let manager = CLLocationManager()
    private var bgSession: CLBackgroundActivitySession?
    private var activity: Activity<LyricsAttributes>?
    private var loop: Task<Void, Never>?
    private var lastTick: Date?
    private var locationCount = 0
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    // Lines of known length, to read off how much fits on the card (criterion 3).
    private let lines: [String] = [
        "♪",
        "短的一行",
        "十个汉字的歌词行测试",
        "这一行刚好是十五个汉字用来测试",
        "一二三四五六七八九十甲乙丙丁戊己庚辛壬癸",
        "这一行特别长一共有二十五个汉字用来看截断效果如何呀",
        "Short line",
        "Thirty letters in this line ok",
        "abcdefghij1234567890ABCDEFGHIJ1234567890",
        "This is a very long English lyric line to see shrinking and truncation",
        "Jag vill känna att jag lever, så länge jag är här",
        "Über sieben Brücken musst du gehn, sieben dunkle Jahre überstehn",
    ]

    private override init() {
        super.init()
        manager.delegate = self
    }

    // MARK: - Start / stop

    func start(source: String) async {
        guard !running else {
            log("START ignored, already running (from \(source))")
            return
        }
        running = true
        tickCount = 0
        maxGap = 0
        longGaps = 0
        lastTick = nil
        startedAt = Date()
        log("START from \(source) app=\(appState) activitiesEnabled=\(ActivityAuthorizationInfo().areActivitiesEnabled) locAuth=\(authName)")

        startLocation()
        for old in Activity<LyricsAttributes>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
        requestActivity()

        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func stop() async {
        loop?.cancel()
        loop = nil
        await activity?.end(nil, dismissalPolicy: .immediate)
        activity = nil
        manager.stopUpdatingLocation()
        bgSession?.invalidate()
        bgSession = nil
        running = false
        log("STOP ticks=\(tickCount) maxGap=\(fmt(maxGap)) longGaps=\(longGaps)")
    }

    /// Side question: once the card has ended, can it be started again while backgrounded?
    func armRestartTest(after seconds: Int) {
        guard !restartArmed else { return }
        restartArmed = true
        log("RESTART TEST armed, fires in \(seconds)s — lock the phone now")
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            log("RESTART TEST ending card, app=\(appState)")
            await activity?.end(nil, dismissalPolicy: .immediate)
            activity = nil
            try? await Task.sleep(for: .seconds(10))
            log("RESTART TEST requesting new card, app=\(appState)")
            requestActivity()
            restartArmed = false
        }
    }

    // MARK: - Internals

    private func startLocation() {
        manager.requestAlwaysAuthorization()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        bgSession = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
    }

    private func requestActivity() {
        do {
            let state = LyricsAttributes.ContentState(
                currentLine: "♪", nextLine: lines[1], seq: tickCount, sentAt: Date())
            activity = try Activity.request(
                attributes: LyricsAttributes(),
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil)
            lastResult = "card request OK"
            log("CARD request OK app=\(appState)")
        } catch {
            lastResult = "card request FAILED: \(error.localizedDescription)"
            log("CARD request FAILED app=\(appState) error=\(error)")
        }
    }

    private func tick() async {
        let now = Date()
        let gap = lastTick.map { now.timeIntervalSince($0) } ?? 0
        lastTick = now
        tickCount += 1
        if gap > maxGap { maxGap = gap }
        if gap > interval * 2 { longGaps += 1 }

        let state = LyricsAttributes.ContentState(
            currentLine: lines[tickCount % lines.count],
            nextLine: lines[(tickCount + 1) % lines.count],
            seq: tickCount,
            sentAt: now)
        var cardState = "none"
        if let activity {
            await activity.update(ActivityContent(state: state, staleDate: nil))
            cardState = String(describing: activity.activityState)
        }
        log("#\(tickCount) gap=\(fmt(gap)) app=\(appState) card=\(cardState) loc=\(locationCount)")
    }

    private var appState: String {
        switch UIApplication.shared.applicationState {
        case .active: return "foreground"
        case .inactive: return "inactive"
        case .background: return "background"
        @unknown default: return "unknown"
        }
    }

    private var authName: String {
        switch manager.authorizationStatus {
        case .notDetermined: return "notDetermined"
        case .restricted: return "restricted"
        case .denied: return "denied"
        case .authorizedAlways: return "always"
        case .authorizedWhenInUse: return "whenInUse"
        @unknown default: return "unknown"
        }
    }

    private func fmt(_ t: TimeInterval) -> String { String(format: "%.1f", t) }

    private func log(_ message: String) {
        let line = "\(stamp.string(from: Date())) \(message)"
        logLines.append(line)
        if logLines.count > 300 { logLines.removeFirst(100) }
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: logURL)
        }
    }

    func clearLog() {
        try? FileManager.default.removeItem(at: logURL)
        logLines = []
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.locationCount += 1 }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let text = "\(error)"
        Task { @MainActor in self.log("LOCATION error \(text)") }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.log("LOCATION auth=\(self.authName)") }
    }
}
