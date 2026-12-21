import SwiftUI
import AVKit

/// 画中画小窗（对应 `PipBadgeOverlay`）：可悬浮播放并带片名徽章。
struct MiniPlayerView: View {
    let player: AVPlayer
    let title: String
    let onClose: () -> Void
    let onExpand: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                VideoPlayer(player: player)
                    .frame(height: MiniPlayerTools.size(width: 240).height)
                // 片名徽章（PipBadgeOverlay）
                Text(MiniPlayerTools.badgeText(title: title, episode: ""))
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .padding(6)
                HStack {
                    Spacer()
                    VStack(spacing: 4) {
                        Button { onExpand() } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(Color.black.opacity(0.6))
                                .clipShape(Circle())
                        }
                        Button { onClose() } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(Color.black.opacity(0.6))
                                .clipShape(Circle())
                        }
                    }
                    .padding(6)
                }
            }
        }
        .frame(width: 240)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(radius: 8)
    }
}
