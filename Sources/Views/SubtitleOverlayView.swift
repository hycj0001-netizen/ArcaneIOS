import SwiftUI
import AVFoundation

/// 外挂字幕叠加层（对应 `SubSwitch`）：按 AVPlayer 当前时间显示 SRT/VTT/ASS 字幕，支持主/次双字幕与样式。
struct SubtitleOverlayView: View {
    let player: AVPlayer
    let cues: [SubtitleCue]
    var secondaryCues: [SubtitleCue] = []
    var style: SubtitleStyle = SubtitleStyleStore.load()

    private func color(_ hex: String) -> Color {
        let c = HexColorTools.components(hex)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.2)) { _ in
            let t = player.currentTime().seconds
            let items = DualSubtitleTools.combine(primary: cues, secondary: secondaryCues, at: t)
            if !items.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        let isSec = item.isSecondary
                        Text(item.cue.text)
                            .font(.system(size: CGFloat(isSec ? style.secondarySize : style.fontSize), weight: style.bold ? .semibold : .regular))
                            .foregroundColor(color(style.textColorHex))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(color(style.backgroundColorHex).opacity(style.backgroundOpacity))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, CGFloat(SubtitleSettings.bottomOffset))
                .allowsHitTesting(false)
            }
        }
    }
}
