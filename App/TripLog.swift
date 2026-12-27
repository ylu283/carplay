import Foundation

/// The diagnostics log of 行程: when the 歌词卡片 was updated and what the app heard from Spotify
/// and the lyrics service. Kept as a text file in the app's own storage so it can be exported.
/// Never holds tokens or locations.
@MainActor
final class TripLog {
    let fileURL = URL.applicationSupportDirectory.appendingPathComponent("trip-log.txt")
    private var handle: FileHandle?
    private var lastCardUpdate: Date?
    private var cardUpdates = 0
    private static let sizeLimit = 1_000_000
    private let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    init() {
        let files = FileManager.default
        try? files.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !files.fileExists(atPath: fileURL.path) {
            files.createFile(atPath: fileURL.path, contents: nil)
        }
    }

    /// Marks the start of a 行程, first dropping the oldest half of a log that has grown large.
    func beginTrip() {
        try? handle?.close()
        handle = nil
        if let data = try? Data(contentsOf: fileURL), data.count > Self.sizeLimit {
            let recent = data.suffix(Self.sizeLimit / 2)
            // Start at a line boundary.
            let start = recent.firstIndex(of: UInt8(ascii: "\n")).map { $0 + 1 } ?? recent.startIndex
            try? recent[start...].write(to: fileURL, options: .atomic)
        }
        lastCardUpdate = nil
        cardUpdates = 0
        record("trip start")
    }

    func record(_ event: String) {
        if handle == nil {
            handle = try? FileHandle(forWritingTo: fileURL)
            _ = try? handle?.seekToEnd()
        }
        try? handle?.write(contentsOf: Data("\(timestamp.string(from: Date())) \(event)\n".utf8))
    }

    /// Records one update of the 歌词卡片 and how long it has been since the one before.
    func recordCardUpdate() {
        let now = Date()
        cardUpdates += 1
        let gap = lastCardUpdate.map { String(format: " +%.1fs", now.timeIntervalSince($0)) } ?? ""
        lastCardUpdate = now
        record("card update #\(cardUpdates)\(gap)")
    }
}
