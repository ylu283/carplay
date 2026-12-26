// PROTOTYPE — throwaway. Answers Q19 only.
import ActivityKit
import Foundation

struct LyricsAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var currentLine: String
        var nextLine: String
        /// Update counter, shown on the card so a stalled card is visible at a glance.
        var seq: Int
        /// When the app sent this update; compare with the car clock.
        var sentAt: Date
    }
}
