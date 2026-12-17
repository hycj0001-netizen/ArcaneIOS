import SwiftUI
import AVKit
import Combine

final class PlayerController: ObservableObject {
    let player = AVPlayer()
    @Published var errorText: String?
    @Published var displayTitle: String = ""

    private var statusCancellable: AnyCancellable?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
    }

    func load(episode: CmsEpisode, title: String) {
        displayTitle = title
        errorText = nil
        let raw = episode.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
        guard let url = URL(string: normalized) else {
            errorText = "播放地址无效：\(raw)"
            return
        }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return
        }
        let item = AVPlayerItem(url: url)
        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                if status == .failed {
                    self?.errorText = "播放失败：\(item.error?.localizedDescription ?? "未知错误")"
                }
            }
        player.replaceCurrentItem(with: item)
        player.play()
    }

    func stop() {
        statusCancellable?.cancel()
        statusCancellable = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

struct PlayerView: View {
    let episode: CmsEpisode
    let title: String

    @StateObject private var controller = PlayerController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoPlayer(player: controller.player)
                .ignoresSafeArea()
            if let error = controller.errorText {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Text("AVPlayer 原生支持 HLS(m3u8)/MP4；MKV、FLV 等封装格式需要 M2 阶段的 libmpv / VLCKit 解码内核。")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .padding()
                .background(Color.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            controller.load(episode: episode, title: title)
        }
        .onDisappear {
            controller.stop()
        }
    }
}
