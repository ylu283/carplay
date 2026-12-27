import SwiftUI

@main
struct LyricsCardApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @ObservedObject private var trip = TripController.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if trip.inTrip {
                        Button("停止", role: .destructive) { Task { await trip.stop() } }
                    } else {
                        Button("开始") { Task { await trip.start() } }
                    }
                } footer: {
                    Text(trip.inTrip ? "行程中：歌词卡片正在显示示例歌词。" : "点「开始」后，歌词卡片会出现在锁屏和 CarPlay Dashboard。")
                }
                if let error = trip.lastError {
                    Section("最近的错误") {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("歌词卡片")
            .task { await trip.endLeftoverCard() }
        }
    }
}
