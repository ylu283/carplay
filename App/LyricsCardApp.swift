import AuthenticationServices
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
    @ObservedObject private var spotify = TripController.shared.spotify
    @ObservedObject private var keepAlive = TripController.shared.keepAlive
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var signInError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("行程", value: trip.inTrip ? "进行中" : "未开始")
                    if trip.inTrip {
                        Button("停止", role: .destructive) { Task { await trip.stop() } }
                    } else {
                        Button("开始") { Task { await trip.start() } }
                    }
                } footer: {
                    Text(trip.inTrip ? "行程中：歌词卡片跟随 Spotify 的播放进度。" : "点「开始」后，歌词卡片会出现在锁屏和 CarPlay Dashboard。")
                }
                Section("Spotify") {
                    if spotify.isSignedIn {
                        LabeledContent("Spotify", value: "已连接")
                        Button("退出登录", role: .destructive) { spotify.signOut() }
                    } else {
                        if spotify.signInExpired {
                            Label("Spotify 登录已失效，歌词卡片无法跟随播放。请重新登录。", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        } else {
                            LabeledContent("Spotify", value: "未登录")
                        }
                        Button(spotify.signInExpired ? "重新登录 Spotify" : "登录 Spotify") { Task { await signIn() } }
                    }
                    if let signInError {
                        Text(signInError).foregroundStyle(.red)
                    }
                }
                if trip.inTrip {
                    Section("当前曲目") {
                        Text(trip.trackTitle ?? "没有在播放音乐")
                        LabeledContent("同步歌词", value: lyricsStatusText)
                    }
                }
                if keepAlive.isRefused {
                    Section {
                        Label("定位权限被拒绝，锁屏后歌词卡片会停止更新。请在「设置」里把本 App 的定位改为「始终」。", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
                if let error = trip.lastError {
                    Section("最近的错误") {
                        Text(error.message).foregroundStyle(.red)
                        Text(error.occurredAt, format: .dateTime.month().day().hour().minute().second())
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    ShareLink("导出日志", item: trip.log.fileURL)
                } footer: {
                    Text("日志记录行程中歌词卡片的更新时间、播放的曲目和遇到的问题，不含登录凭证和位置。")
                }
            }
            .navigationTitle("歌词卡片")
            .task { await trip.endLeftoverCard() }
        }
    }

    private var lyricsStatusText: String {
        switch trip.lyricsStatus {
        case .noTrack: return "—"
        case .looking: return "查询中"
        case .found: return "有"
        case .noSyncedLyrics: return "没有"
        case .unavailable: return "歌词服务连不上"
        }
    }

    private func signIn() async {
        signInError = nil
        do {
            let callback = try await webAuthenticationSession.authenticate(
                using: try spotify.beginSignIn(), callbackURLScheme: spotify.callbackScheme)
            try await spotify.finishSignIn(callback: callback)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            signInError = error.localizedDescription
        }
    }
}
