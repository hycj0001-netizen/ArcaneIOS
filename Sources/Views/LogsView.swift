import SwiftUI

/// 运行日志（对应 `LibraryScreensKt` 的「运行日志」）。
struct LogsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var copied = false

    var body: some View {
        List {
            if appState.logs.isEmpty {
                Text("暂无日志").foregroundStyle(.secondary)
            }
            ForEach(appState.logs) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(entry.level)
                            .font(.caption2.bold())
                            .foregroundStyle(color(for: entry.level))
                        Spacer()
                        Text(Self.timeText(entry.date))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(entry.message)
                        .font(.caption)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
            }
        }
        .navigationTitle("运行日志")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("复制全部日志") {
                        UIPasteboard.general.string = LogTools.exportText(appState.logs)
                        copied = true
                    }
                    .disabled(appState.logs.isEmpty)
                    Button("清空日志", role: .destructive) { appState.clearLogs() }
                        .disabled(appState.logs.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if copied {
                Text("已复制到剪贴板")
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.7))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .padding(.bottom, 20)
                    .task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
            }
        }
    }

    private func color(for level: String) -> Color {
        switch level {
        case "ERROR": return .red
        case "WARN": return .orange
        default: return .secondary
        }
    }

    static func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm:ss"
        return f.string(from: date)
    }
}
