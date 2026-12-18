import SwiftUI
import AVKit

/// 本地已下载文件播放（对应 `DownloadCenter` 的「下载后内置播放」）。
struct LocalPlayerView: View {
    let url: URL
    let title: String
    @StateObject private var controller = PlayerController()
    @State private var didLoad = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AVPlayerViewControllerRepresentable(player: controller.player)
                .ignoresSafeArea()
            if let error = controller.errorText {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding()
                    .background(Color.black.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            controller.loadLocal(url: url)
        }
        .onDisappear {
            controller.stop()
        }
    }
}
