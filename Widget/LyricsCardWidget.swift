import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LyricsCardWidgetBundle: WidgetBundle {
    var body: some Widget {
        LyricsCardLiveActivity()
    }
}

struct LyricsCardLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsCardAttributes.self) { context in
            LyricsCardView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.currentLine).lineLimit(1)
                }
            } compactLeading: {
                Text(LyricsCardAttributes.placeholderText)
            } compactTrailing: {
                EmptyView()
            } minimal: {
                Text(LyricsCardAttributes.placeholderText)
            }
        }
        // CarPlay Dashboard renders the small family.
        .supplementalActivityFamilies([.small])
    }
}

/// 当前行 on up to two lines, 下一行 on one, nothing else; dimmed while playback is not moving.
/// Sizes were settled on the car screen.
struct LyricsCardView: View {
    @Environment(\.activityFamily) private var family
    let state: LyricsCardAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(state.currentLine)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
            Text(state.nextLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.tail)
        }
        .opacity(state.isDimmed ? 0.4 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(family == .small ? 6 : 14)
    }
}
