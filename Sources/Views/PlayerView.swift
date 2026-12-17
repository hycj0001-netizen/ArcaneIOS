import SwiftUI
import AVKit
import Combine

final class PlayerController: ObservableObject {
    let player = AVPlayer()
    @Published var errorText: String?
    @Published var rate: Double = 1.0

    private var statusCancellable: AnyCancellable?
    private var timeObserver: Any?
    private var currentKey: String = ""
    private var pendingSeek: Double?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
    }

    func load(video: CmsVideo, episode: CmsEpisode) {
        stop()
        errorText = nil
        rate = 1.0
        pendingSeek = nil

        let raw = episode.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
        guard let url = URL(string: normalized) else {
            errorText = "播放地址无效：\(raw)"
            return
        }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            errorText = "不支持的播放地址：\(raw)"
            return
        }

        currentKey = "arcane.progress." + url.absoluteString
        let saved = UserDefaults.standard.double(forKey: currentKey)
        if saved > 3 { pendingSeek = saved }

        let item = AVPlayerItem(url: url)
        let key = currentKey
        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                if status == .readyToPlay {
                    if let seek = self.pendingSeek {
                        self.pendingSeek = nil
                        let target = CMTime(seconds: seek, preferredTimescale: 600)
                        self.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    self.player.rate = Float(self.rate)
                } else if status == .failed {
                    self.errorText = "播放失败：\(item.error?.localizedDescription ?? "未知错误")"
                }
            }
        player.replaceCurrentItem(with: item)

        // 每 2 秒记录一次播放进度（UserDefaults，key 为播放地址）
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 2, preferredTimescale: 600), queue: .main) { [weak self] time in
            guard let self = self else { return }
            let t = time.seconds
            let duration = self.player.currentItem?.duration.seconds ?? 0
            if t.isFinite && t > 1 && t < 200000 {
                // 临近片尾时不保存，下次从头播放
                if duration.isFinite && duration > 30 && t > duration - 5 { return }
                UserDefaults.standard.set(t, forKey: key)
                _ = self.currentKey
            }
        }
    }

    /// 直播流：不记录进度，只做播放与失败提示。
    func loadLive(urlString: String) {
        stop()
        errorText = nil
        rate = 1.0
        pendingSeek = nil
        let raw = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            errorText = "直播地址无效：\(raw)"
            return
        }
        let item = AVPlayerItem(url: url)
        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                if status == .readyToPlay {
                    self.player.rate = Float(self.rate)
                } else if status == .failed {
                    self.errorText = "播放失败：\(item.error?.localizedDescription ?? "未知错误")"
                }
            }
        player.replaceCurrentItem(with: item)
    }

    func setRate(_ r: Double) {
        rate = r
        if player.currentItem != nil && player.timeControlStatus != .paused {
            player.rate = Float(r)
        }
    }

    func stop() {
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
            timeObserver = nil
        }
        statusCancellable?.cancel()
        statusCancellable = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

struct PlayerView: View {
    let video: CmsVideo
    let episode: CmsEpisode

    @EnvironmentObject private var appState: AppState
    @StateObject private var controller = PlayerController()

    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]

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
                    Text("AVPlayer 原生支持 HLS(m3u8) / MP4；MKV、FLV 等封装格式需要 M2 阶段的 libmpv / VLCKit 解码内核。")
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
        .navigationTitle(video.name + " " + episode.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    ForEach(rates, id: \.self) { r in
                        Button {
                            controller.setRate(r)
                        } label: {
                            Text(String(format: "%.2gx", r))
                        }
                    }
                } label: {
                    Text(String(format: "%.2gx", controller.rate))
                }
            }
        }
        .onAppear {
            appState.recordWatch(video: video, episode: episode)
            controller.load(video: video, episode: episode)
        }
        .onDisappear {
            controller.stop()
        }
    }
}
