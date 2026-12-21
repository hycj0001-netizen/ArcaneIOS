import SwiftUI

/// 发送弹幕面板（对应 `PlaybackDanmakuKt` 的弹幕发送）。
struct DanmakuSendSheet: View {
    @Binding var text: String
    let onSend: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("输入弹幕内容", text: $text)
                        .onSubmit { send() }
                }
                Section {
                    Text("弹幕将以当前播放时间出现在画面上（本地即时显示）。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("发送弹幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("发送") { send() }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func send() {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        onSend(s)
        dismiss()
    }
}
