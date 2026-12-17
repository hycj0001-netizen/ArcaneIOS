import SwiftUI
import AVKit
import Combine
#if canImport(MobileVLCKit)
import MobileVLCKit
#endif

/// 对应 FongMi `PlayerActivity` 的播放内核状态机（AVPlayer 版）。
final class PlayerController: ObservableObject {
    let player = AVPlayer()
    @Published var errorText: String?
    @Published var rate: Double = 1.0
    @Published var currentEpisodeIndex: Int = 0
    @Published var isReady: Bool = false
    /// 当前播放进度/时长（秒），供进度条与信息面板展示。
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0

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
        currentTime = 0
        duration = 0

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
                    let d = item.duration.seconds
                    if d.isFinite { self.duration = d }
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

        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] time in
            guard let self = self, !self.isLive else { return }
            let t = time.seconds
            let d = self.player.currentItem?.duration.seconds ?? 0
            if t.isFinite {
                self.currentTime = t
                if d.isFinite && d > 0 { self.duration = d }
            }
            if t.isFinite && t > 1 && t < 200000 {
                if d.isFinite && d > 30 && t > d - 5 { return }
                UserDefaults.standard.set(t, forKey: key)
            }
        }
    }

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

    func loadLive(urlString: String) {
        isLive = true
        stopPlayback()
        errorText = nil
        isReady = false
        rate = 1.0
        pendingSeek = nil
        currentTime = 0
        duration = 0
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
    @EnvironmentObject private var modPrefs: ModPrefs
    @StateObject private var controller = PlayerController()
    @StateObject private var vlcController = VLCPlayerController()
    @State private var showingInfo = false
    @State private var showLockHint = false
    @State private var holdingSpeed = false

    private let rates: [Double] = [0.75, 1.0, 1.25, 1.5, 2.0]

    private var playbackURL: URL {
        let raw = episode.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
        return URL(string: normalized) ?? URL(string: "about:blank")!
    }

    private var resolvedEngine: PlaybackEngine {
        appState.playbackEngine.resolve(for: playbackURL)
    }

    private var useVLC: Bool {
        #if canImport(MobileVLCKit)
        return resolvedEngine == .vlc
        #else
        return false
        #endif
    }

    private var activeRate: Double {
        useVLC ? vlcController.rate : controller.rate
    }

    private var currentTime: Double {
        useVLC ? vlcController.time : controller.currentTime
    }

    private var totalDuration: Double {
        useVLC ? vlcController.duration : controller.duration
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            playerSurface
            if let error = useVLC ? vlcController.errorText : controller.errorText {
                errorOverlay(error)
            }
            if (useVLC ? vlcController.isReady : controller.isReady), !controller.episodes.isEmpty {
                episodeBar
            }
        }
        .navigationTitle(video.name + " " + episode.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(content: playerToolbar)
        .onAppear {
            reloadCurrent()
        }
        .onDisappear {
            controller.stop()
            vlcController.stop()
        }
        .sheet(isPresented: $showingInfo) {
            PlayerInfoSheet(
                video: video,
                episode: episode,
                engineName: useVLC ? "VLC (libvlc)" : "AVPlayer",
                rate: activeRate,
                currentTime: currentTime,
                duration: totalDuration,
                url: episode.url,
                availableEngines: PlaybackEngine.allCases
            )
        }
        .onLongPressGesture(minimumDuration: 0.5, maximumDistance: 60, perform: {
            guard modPrefs.longPressSpeed else { return }
            holdingSpeed = true
            applyRate(2.0)
        }, onPressingChanged: { pressing in
            if !pressing && holdingSpeed {
                holdingSpeed = false
                applyRate(1.0)
            }
        })
    }

    @ViewBuilder private var playerSurface: some View {
        if useVLC {
            VLCPlayerView(controller: vlcController)
                .ignoresSafeArea()
        } else {
            AVPlayerViewControllerRepresentable(player: controller.player)
                .ignoresSafeArea()
        }
    }

    @ToolbarContentBuilder
    private func playerToolbar() -> some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                ForEach(rates, id: \.self) { r in
                    Button {
                        applyRate(r)
                    } label: {
                        Text(String(format: "%.2gx", r) + (abs(r - activeRate) < 0.01 ? " ✓" : ""))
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
                Button("播放信息") { showingInfo = true }
            } label: {
                Text(String(format: "%.2gx", activeRate))
            }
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
            Text("AVPlayer 原生支持 HLS(m3u8) / MP4；MKV、FLV 等封装格式在集成 MobileVLCKit 后自动走 VLC 内核。")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .padding()
        .background(Color.black.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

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
    }
}

/// 播放信息面板（对应 `PlaybackInfoDialogKt`）：内核、倍速、进度、地址。
struct PlayerInfoSheet: View {
    let video: CmsVideo
    let episode: CmsEpisode
    let engineName: String
    let rate: Double
    let currentTime: Double
    let duration: Double
    let url: String
    let availableEngines: [PlaybackEngine]

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("影片") {
                    LabeledContent("片名", value: video.name)
                    LabeledContent("选集", value: episode.name)
                    if !video.remark.isEmpty { LabeledContent("状态", value: video.remark) }
                    if !video.year.isEmpty { LabeledContent("年份", value: video.year) }
                }
                Section("播放") {
                    LabeledContent("内核", value: engineName)
                    LabeledContent("倍速", value: String(format: "%.2gx", rate))
                    LabeledContent("进度", value: "\(Self.fmt(currentTime)) / \(Self.fmt(duration))")
                    LabeledContent("线路数", value: "\(video.playFrom.count)")
                }
                Section("播放地址") {
                    Text(url).font(.caption).textSelection(.enabled)
                }
            }
            .navigationTitle("播放信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    static func fmt(_ t: Double) -> String {
        guard t.isFinite && t >= 0 else { return "00:00" }
        let total = Int(t)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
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
