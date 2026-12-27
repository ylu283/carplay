import ActivityKit
import LyricsCore

/// Publishes card content to the Live Activity that is the 歌词卡片.
@MainActor
final class CardPresenter {
    private var activity: Activity<LyricsCardAttributes>?

    /// Starts the 歌词卡片. Only succeeds while the app is in the foreground.
    func start(showing content: CardContent) async throws {
        for stale in Activity<LyricsCardAttributes>.activities {
            await stale.end(nil, dismissalPolicy: .immediate)
        }
        activity = try Activity.request(
            attributes: LyricsCardAttributes(),
            content: ActivityContent(state: Self.state(for: content), staleDate: nil),
            pushType: nil)
    }

    func show(_ content: CardContent) async {
        await activity?.update(ActivityContent(state: Self.state(for: content), staleDate: nil))
    }

    func end() async {
        await activity?.end(nil, dismissalPolicy: .immediate)
        activity = nil
    }

    private static func state(for content: CardContent) -> LyricsCardAttributes.ContentState {
        LyricsCardAttributes.ContentState(
            currentLine: text(for: content.currentLine),
            nextLine: content.nextLine.map(text(for:)) ?? "",
            dimmed: false)
    }

    private static func text(for line: CardLine) -> String {
        switch line {
        case .lyric(let text): return text
        case .placeholder: return "♪"
        }
    }
}
