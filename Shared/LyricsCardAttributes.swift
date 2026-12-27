import ActivityKit
import Foundation

/// The Live Activity behind the 歌词卡片.
struct LyricsCardAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Text of the 当前行, or the 占位.
        var currentLine: String
        /// Text of the 下一行; empty when there is none.
        var nextLine: String
        /// True while playback is not moving (paused, or nothing playing): the card holds still, dimmed.
        var isDimmed: Bool
    }

    /// What the 歌词卡片 shows as 占位.
    static let placeholderText = "♪"
}
