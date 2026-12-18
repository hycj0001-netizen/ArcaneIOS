import SwiftUI
import AVFoundation

/// 弹幕叠加层：用 Canvas 按 AVPlayer 当前播放时间绘制滚动/顶部/底部弹幕（对应 `PlaybackDanmakuKt`）。
struct DanmakuOverlayView: View {
    let player: AVPlayer
    let comments: [DanmakuComment]
    var opacity: Double = DanmakuSettings.opacity
    var scrollWindow: Double = DanmakuSettings.scrollWindow
    var scale: Double = DanmakuSettings.scale

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
            Canvas { context, size in
                let t = player.currentTime().seconds
                guard t.isFinite else { return }
                let active = DanmakuParser.active(comments, at: t, window: scrollWindow)
                let laneHeight: CGFloat = 26 * CGFloat(scale)
                let topInset: CGFloat = 44
                let laneCount = max(1, Int((size.height - topInset - 80) / laneHeight))
                context.opacity = opacity
                for (i, c) in active.enumerated() {
                    let p = DanmakuParser.progress(c, at: t, window: scrollWindow)
                    let fontSize = CGFloat(min(34, max(14, Double(c.fontSize) * 0.62 * scale)))
                    let text = Text(c.text)
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundColor(Color(argb: 0xFF000000 | c.color))
                    let estWidth = CGFloat(c.text.count) * fontSize
                    if c.isScrolling {
                        let x = size.width - CGFloat(p) * (size.width + estWidth)
                        let lane = i % laneCount
                        let y = topInset + CGFloat(lane) * laneHeight
                        context.draw(text, at: CGPoint(x: x, y: y), anchor: .leading)
                    } else if c.isTop {
                        let lanes = max(1, laneCount / 2)
                        let y = topInset + CGFloat(i % lanes) * laneHeight
                        context.draw(text, at: CGPoint(x: size.width / 2, y: y), anchor: .center)
                    } else {
                        let lanes = max(1, laneCount / 2)
                        let y = size.height - 70 - CGFloat(i % lanes) * laneHeight
                        context.draw(text, at: CGPoint(x: size.width / 2, y: y), anchor: .center)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 粘贴弹幕文本（B 站 XML / JSON 数组）的导入面板。
struct DanmakuImportSheet: View {
    @Binding var input: String
    let errorText: String?
    let count: Int
    let onImport: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $input)
                        .frame(minHeight: 200)
                        .font(.caption)
                } header: {
                    Text("粘贴弹幕内容（B 站 XML 或 JSON 数组）")
                } footer: {
                    if let e = errorText {
                        Text(e).foregroundStyle(.orange)
                    } else if count > 0 {
                        Text("已加载 \(count) 条弹幕").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("加载弹幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("解析并加载", action: onImport) }
            }
        }
    }
}
