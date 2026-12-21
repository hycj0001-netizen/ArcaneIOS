import SwiftUI
import AVFoundation

/// 外挂字幕叠加层（对应 `SubSwitch`）：按 AVPlayer 当前时间显示 SRT/VTT/ASS 字幕。
struct SubtitleOverlayView: View {
    let player: AVPlayer
    let cues: [SubtitleCue]
    var size: Double = SubtitleSettings.size
    var bottomOffset: Double = SubtitleSettings.bottomOffset

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.2)) { _ in
            let t = player.currentTime().seconds
            let active = SubtitleParser.active(cues, at: t)
            if !active.isEmpty {
                VStack(spacing: 4) {
                    ForEach(active) { cue in
                        Text(cue.text)
                            .font(.system(size: CGFloat(size), weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, CGFloat(bottomOffset))
                .allowsHitTesting(false)
            }
        }
    }
}
