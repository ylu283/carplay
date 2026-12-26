// PROTOTYPE — throwaway. The 歌词卡片 layout under test.
import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LyricsSpikeWidgetBundle: WidgetBundle {
    var body: some Widget {
        LyricsLiveActivity()
    }
}

struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsAttributes.self) { context in
            LyricsCardView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.currentLine).lineLimit(1)
                }
            } compactLeading: {
                Text("♪")
            } compactTrailing: {
                Text("#\(context.state.seq)")
            } minimal: {
                Text("♪")
            }
        }
        // .small is what CarPlay Dashboard (and Apple Watch) render.
        .supplementalActivityFamilies([.small])
    }
}

struct LyricsCardView: View {
    @Environment(\.activityFamily) private var family
    let state: LyricsAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            // 当前行: up to two lines, shrink to 75%, then truncate.
            Text(state.currentLine)
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
            // 下一行: one line.
            Text(state.nextLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(family == .small ? 6 : 14)
    }
}
