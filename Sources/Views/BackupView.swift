import SwiftUI

/// 备份与恢复（对应 `LibraryScreensKt` 的「导出备份 / 从文件恢复」）。
struct BackupView: View {
    @EnvironmentObject private var appState: AppState
    @State private var exportedText: String?
    @State private var importText = ""
    @State private var message: String?
    @State private var showImport = false

    var body: some View {
        List {
            Section("导出备份") {
                Button("生成备份") {
                    exportedText = appState.makeBackup().exportJSON()
                    message = exportedText == nil ? "备份生成失败" : "已生成备份，可复制保存"
                }
                if let text = exportedText {
                    Text(text)
                        .font(.caption2)
                        .textSelection(.enabled)
                        .lineLimit(10)
                    Button("复制到剪贴板") {
                        UIPasteboard.general.string = text
                        message = "已复制到剪贴板"
                    }
                }
            }
            Section("从备份恢复") {
                Button("粘贴 JSON 恢复") { showImport = true }
                if let m = message {
                    Text(m).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("备份与恢复")
        .sheet(isPresented: $showImport) {
            NavigationStack {
                Form {
                    Section {
                        TextEditor(text: $importText)
                            .frame(minHeight: 220)
                            .font(.caption)
                    }
                    Section {
                        Button("恢复") {
                            if let backup = ArcaneBackup.importJSON(importText) {
                                appState.restore(backup)
                                message = "已恢复：订阅 \(backup.subscriptions.count) 个，历史 \(backup.history.count) 条，收藏 \(backup.favorites.count) 条"
                                showImport = false
                                importText = ""
                            } else {
                                message = "备份内容不是有效的 JSON"
                            }
                        }
                    }
                }
                .navigationTitle("粘贴备份 JSON")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showImport = false }
                    }
                }
            }
        }
    }
}
