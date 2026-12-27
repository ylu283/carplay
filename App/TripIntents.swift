import AppIntents

/// The Shortcuts action that starts a 行程, meant for a "when CarPlay connects" automation.
/// Being a `LiveActivityIntent` is what lets it start the 歌词卡片 without the app on screen.
struct StartTripIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "开始歌词卡片"
    static let description = IntentDescription("开始行程：歌词卡片出现在 CarPlay Dashboard 和锁屏，跟随 Spotify 播放。已在行程中时什么也不做。")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        let trip = TripController.shared
        await trip.start(from: .shortcut)
        guard trip.inTrip else {
            throw TripIntentError(message: trip.lastError?.message ?? "无法启动歌词卡片。")
        }
        return .result()
    }
}

/// The Shortcuts action that ends the 行程, meant for a "when CarPlay disconnects" automation.
struct StopTripIntent: AppIntent {
    static let title: LocalizedStringResource = "停止歌词卡片"
    static let description = IntentDescription("结束行程：歌词卡片消失，并停止定位。不在行程中时什么也不做。")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await TripController.shared.stop(from: .shortcut)
        return .result()
    }
}

/// Why a Shortcuts action could not do its job, in words Shortcuts shows to the user.
struct TripIntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    var localizedStringResource: LocalizedStringResource { "\(message)" }
}
