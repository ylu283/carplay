// PROTOTYPE — throwaway.
import AppIntents
import SwiftUI

@main
struct LyricsSpikeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @ObservedObject private var engine = SpikeEngine.shared

    var body: some View {
        NavigationStack {
            List {
                Section("控制") {
                    if engine.running {
                        Button("停止", role: .destructive) { Task { await engine.stop() } }
                        Button("后台重启测试（60 秒后结束并重新启动卡片）") {
                            engine.armRestartTest(after: 60)
                        }
                        .disabled(engine.restartArmed)
                    } else {
                        Button("开始") { Task { await engine.start(source: "button") } }
                    }
                }
                Section("结果") {
                    row("状态", engine.running ? "运行中" : "已停止")
                    row("开始时间", engine.startedAt?.formatted(date: .omitted, time: .standard) ?? "—")
                    row("更新次数", "\(engine.tickCount)")
                    row("最长间隔", String(format: "%.1f 秒", engine.maxGap))
                    row("超过 8 秒的间隔", "\(engine.longGaps) 次")
                    row("卡片", engine.lastResult)
                }
                Section("日志") {
                    ShareLink("导出完整日志", item: engine.logURL)
                    Button("清空日志", role: .destructive) { engine.clearLog() }
                    ForEach(Array(engine.logLines.suffix(40).reversed().enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption2.monospaced())
                    }
                }
            }
            .navigationTitle("歌词卡片验证")
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}

// Side question: can a Shortcuts "CarPlay connects" automation start the card
// without opening the app?
struct StartLyricsSpikeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "开始歌词卡片验证"

    func perform() async throws -> some IntentResult {
        await SpikeEngine.shared.start(source: "intent")
        return .result()
    }
}

struct StopLyricsSpikeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "停止歌词卡片验证"

    func perform() async throws -> some IntentResult {
        await SpikeEngine.shared.stop()
        return .result()
    }
}
