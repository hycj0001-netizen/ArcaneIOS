import SwiftUI
import AVKit
import Combine
#if canImport(MobileVLCKit)
import MobileVLCKit
#endif

/// 对应 FongMi `PlayerActivity` 的播放内核状态机（AVPlayer 版）。
/// 进度保存、倍速、续播都在这里；UI 只负责展示。
final class PlayerController: ObservableObject {
    let player = AVPlayer()
    @Published var errorText: String?
    @Published var rate: Double = 1.0
    @Published var currentEpisodeIndex: Int = 0
    @Published var isReady: Bool = false

    private var statusCancellable: AnyCancellable?
    private var timeObserver: Any?
    private var currentKey: String = ""
    private var pendingSeek: Double?
    private var currentEpisode: CmsEpisode?
    private var currentVideo: CmsVideo?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
    }

    var episodes: [CmsEpisode] {
        guard let v = currentVideo, v.episodes.indices.contains(currentEpisodeIndex) else { return [] }
        return v.episodes[currentEpisodeIndex]
    }

    /// 是否为直播（直播不记录进度）。
    private var isLive: Bool = false

    func load(video: CmsVideo, episode: CmsEpisode, episodeIndex: Int = 0) {
        currentVideo = video
        currentEpisode = episode
        currentEpisodeIndex = episodeIndex
        isLive = false
        stopPlayback()
        errorText = nil
        isReady = false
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
                    self.isReady = true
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
            guard let self = self, !self.isLive else { return }
            let t = time.seconds
            let duration = self.player.currentItem?.duration.seconds ?? 0
            if t.isFinite && t > 1 && t < 200000 {
                // 临近片尾时不保存，下次从头播放
                if duration.isFinite && duration > 30 && t > duration - 5 { return }
                UserDefaults.standard.set(t, forKey: key)
            }
        }
    }

    /// 切到同一线路的下一集（保留倍速，从新一集已保存的进度继续）。
    func playNextEpisode() {
        guard let v = currentVideo, v.episodes.indices.contains(currentEpisodeIndex) else { return }
        let list = v.episodes[currentEpisodeIndex]
        let next = currentEpisodeIndex + 1
        guard list.indices.contains(next) else { return }
        let keepRate = rate
        load(video: v, episode: list[next], episodeIndex: next)
        setRate(keepRate)
    }

    var hasNextEpisode: Bool {
        guard let v = currentVideo, v.episodes.indices.contains(currentEpisodeIndex) else { return false }
        return v.episodes[currentEpisodeIndex].indices.contains(currentEpisodeIndex + 1)
    }

    /// 直播流：不记录进度，只做播放与失败提示。
    func loadLive(urlString: String) {
        isLive = true
        stopPlayback()
        errorText = nil
        isReady = false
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
                    self.isReady = true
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

    /// 只清理观察者与当前条目，不重置控制器状态（load 内部调用）。
    private func stopPlayback() {
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
            timeObserver = nil
        }
        statusCancellable?.cancel()
        statusCancellable = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func stop() {
        stopPlayback()
    }
}

/// 自定义播放器视图：把 AVPlayer 的 layer 交给 UIView 承载，便于后续叠加自己的控制层。
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        return v
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerView: View {
    let video: CmsVideo
    let episode: CmsEpisode

    @EnvironmentObject private var appState: AppState
    @StateObject private var controller = PlayerController()
    @StateObject private var vlcController = VLCPlayerController()
    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]

    /// 当前实际使用的内核（auto 按地址后缀解析）。
    private var resolvedEngine: PlaybackEngine {
        appState.playbackEngine.resolve(for: playbackURL)
    }

    private var playbackURL: URL {
        let raw = episode.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
        return URL(string: normalized) ?? URL(string: "about:blank")!
    }

    /// 是否走 VLC（仅当编译期已链接 MobileVLCKit 时才可能为 true）。
    private var useVLC: Bool {
        #if canImport(MobileVLCKit)
        return resolvedEngine == .vlc
        #else
        return false
        #endif
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if useVLC {
                // M2 后备内核：VLC 播放 MKV/FLV/TS 等 AVPlayer 不支持的封装
                VLCPlayerView(controller: vlcController)
                    .ignoresSafeArea()
                if let error = vlcController.errorText {
                    errorOverlay(error)
                }
            } else {
                // 原生播放器控制器：自带进度条拖动、字幕/音轨选择、AirPlay、全屏
                AVPlayerViewControllerRepresentable(player: controller.player)
                    .ignoresSafeArea()
                if let error = controller.errorText {
                    errorOverlay(error)
                }
            }
            if (useVLC ? vlcController.isReady : controller.isReady), !controller.episodes.isEmpty {
                episodeBar
            }
        }
        .navigationTitle(video.name + " " + episode.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    ForEach(rates, id: \.self) { r in
                        Button {
                            applyRate(r)
                        } label: {
                            Text(String(format: "%.2gx", r))
                        }
                    }
                    Divider()
                    Menu("播放内核") {
                        ForEach(PlaybackEngine.allCases) { e in
                            Button {
                                appState.setPlaybackEngine(e)
                                reloadCurrent()
                            } label: {
                                Text(e.displayName + (e == appState.playbackEngine ? " ✓" : ""))
                            }
                        }
                    }
                } label: {
                    Text(String(format: "%.2gx", appState.playbackEngine == .vlc ? vlcController.rate : controller.rate))
                }
            }
        }
        .onAppear {
            reloadCurrent()
        }
        .onDisappear {
            controller.stop()
            vlcController.stop()
        }
    }

    private func applyRate(_ r: Double) {
        controller.setRate(r)
        vlcController.setRate(r)
    }

    private func reloadCurrent() {
        let idx = video.episodes.firstIndex(where: { $0.contains(episode) }) ?? 0
        appState.recordWatch(video: video, episode: episode)
        controller.stop()
        vlcController.stop()
        if useVLC {
            vlcController.load(url: playbackURL)
        } else {
            controller.load(video: video, episode: episode, episodeIndex: idx)
        }
    }

    @ViewBuilder
    private func errorOverlay(_ error: String) -> some View {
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

    /// 底部选集条：当前线路的剧集列表，横向滚动。
    private var episodeBar: some View {
        VStack {
            Spacer()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(controller.episodes.enumerated()), id: \.offset) { idx, ep in
                        Button {
                            appState.recordWatch(video: video, episode: ep)
                            controller.stop()
                            vlcController.stop()
                            if useVLC {
                                let raw = ep.url.trimmingCharacters(in: .whitespacesAndNewlines)
                                let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
                                if let u = URL(string: normalized) { vlcController.load(url: u) }
                            } else {
                                controller.load(video: video, episode: ep, episodeIndex: idx)
                            }
                        } label: {
                            Text(ep.name)
                                .font(.caption)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(idx == controller.currentEpisodeIndex ? Color.accentColor : Color.black.opacity(0.55))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(Color.black.opacity(0.35))
        }
        .allowsHitTesting(true)
    }
}

/// AVPlayerViewController 的 SwiftUI 包装（保留原生控制界面）。
struct AVPlayerViewControllerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.showsPlaybackControls = true
        vc.allowsPictureInPicturePlayback = true
        vc.updatesNowPlayingInfoCenter = true
        vc.entersFullScreenWhenPlaybackBegins = false
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}

private extension CmsEpisode {
    func contains(_ other: CmsEpisode) -> Bool {
        name == other.name && url == other.url
    }
}
