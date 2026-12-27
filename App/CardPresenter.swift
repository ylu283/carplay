import ActivityKit
import LyricsCore

/// Publishes card content to the Live Activity that is the 歌词卡片.
@MainActor
final class CardPresenter {
    private var activity: Activity<LyricsCardAttributes>?

    /// Starts the 歌词卡片. Only succeeds while the app is in the foreground.
    func start(showing content: CardContent) async throws {
        await endAll()
        activity = try Activity.request(
            attributes: LyricsCardAttributes(), content: Self.activityContent(for: content), pushType: nil)
    }

    func show(_ content: CardContent) async {
        await activity?.update(Self.activityContent(for: content))
    }

    /// Ends every 歌词卡片, including one left behind by an earlier launch of the app.
    func endAll() async {
        for existing in Activity<LyricsCardAttributes>.activities {
            await existing.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
    }

    /// Returns once the current 歌词卡片 has been ended or dismissed, by anyone.
    func waitUntilEnded() async {
        guard let activity else { return }
        for await state in activity.activityStateUpdates where state == .ended || state == .dismissed {
            return
        }
    }

    private static func activityContent(for content: CardContent) -> ActivityContent<LyricsCardAttributes.ContentState> {
        ActivityContent(
            state: LyricsCardAttributes.ContentState(
                currentLine: text(for: content.currentLine),
                nextLine: content.nextLine.map(text(for:)) ?? "",
                isDimmed: content.isDimmed),
            staleDate: nil)
    }

    private static func text(for line: CardLine) -> String {
        switch line {
        case .lyric(let text): return text
        case .placeholder: return LyricsCardAttributes.placeholderText
        }
    }
}
