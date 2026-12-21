import SwiftUI
import AVFoundation

/// 进度浮层（对应 `ProgressOverlay`）：播放时左下角显示的迷你进度条/时间。
struct ProgressOverlayView: View {
    let player: AVPlayer
    let title: String

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5)) { _ in
            let t = player.currentTime().seconds
            let d = player.currentItem?.duration.seconds ?? 0
            if t.isFinite && t > 0 {
                HStack(spacing: 8) {
                    Text(title).font(.caption2).lineLimit(1)
                    GeometryReader { geo in
                        let ratio = d.isFinite && d > 0 ? min(1, t / d) : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.25))
                            Capsule().fill(Color.accentColor).frame(width: geo.size.width * ratio)
                        }
                    }
                    .frame(height: 3)
                    Text("\(PlaybackTools.formatDuration(t)) / \(PlaybackTools.formatDuration(d))")
                        .font(.caption2)
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.5))
                .clipShape(Capsule())
                .padding(.horizontal, 12)
                .padding(.bottom, episodeBarInset)
                .allowsHitTesting(false)
            }
        }
    }

    /// 有选集条时进度浮层上移，避免遮挡。
    private var episodeBarInset: CGFloat { 60 }
}
