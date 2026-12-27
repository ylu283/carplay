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
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var signInError: String?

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
                    Text(trip.inTrip ? "行程中：歌词卡片跟随 Spotify 的播放进度。" : "点「开始」后，歌词卡片会出现在锁屏和 CarPlay Dashboard。")
                }
                Section("Spotify") {
                    if spotify.isSignedIn {
                        Label("已连接", systemImage: "checkmark.circle.fill")
                        Button("退出登录", role: .destructive) { spotify.signOut() }
                    } else {
                        Button("登录 Spotify") { Task { await signIn() } }
                    }
                    if let signInError {
                        Text(signInError).foregroundStyle(.red)
                    }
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

    private func signIn() async {
        signInError = nil
        do {
            let callback = try await webAuthenticationSession.authenticate(
                using: try spotify.beginSignIn(), callbackURLScheme: SpotifyAuth.callbackScheme)
            try await spotify.finishSignIn(callback: callback)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            signInError = error.localizedDescription
        }
    }
}
