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
    /// 媒体轨道列表（字幕/音轨），来自 AVPlayerItem 的 asset tracks。
    @Published var tracks: [MediaTrackInfo] = []

    private var statusCancellable: AnyCancellable?
    private var timeObserver: Any?
    private var currentKey: String = ""
    private var pendingSeek: Double?
    private var currentEpisode: CmsEpisode?
    private var currentVideo: CmsVideo?

    // 播放增强（来自 ModPrefs）
    var autoNextEnabled = true
    var skipIntroSeconds: Double = 0
    var skipOutroSeconds: Double = 0
    /// 自动切到下一集后回调（供上层记录观看历史）。
    var onAutoNext: ((CmsEpisode) -> Void)?
    /// 播放中每秒回调（供上层累计观看时长）。
    var onWatchTick: (() -> Void)?
    /// 预加载开关（对应 PreloadSettings）。
    var preloadEnabled = false
    private var preloadURLs: [String] = []
    private var didSkipIntro = false
    private var didSkipOutro = false
    private var endObserver: NSObjectProtocol?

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
        didSkipIntro = false
        didSkipOutro = false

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
        // 播完自动下一集：监听当前条目的播放结束通知
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.handleItemEnded()
        }
        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                if status == .readyToPlay {
                    self.isReady = true
                    let d = item.duration.seconds
                    if d.isFinite { self.duration = d }
                    self.reloadTracks(for: item)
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
            // 跳过片头
            if PlaybackTools.shouldSkipIntro(current: t, introSeconds: self.skipIntroSeconds, alreadySkipped: self.didSkipIntro) {
                self.didSkipIntro = true
                let target = CMTime(seconds: self.skipIntroSeconds, preferredTimescale: 600)
                self.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                return
            }
            // 跳过片尾：跳到结尾，触发结束通知（自动下一集）
            if PlaybackTools.shouldSkipOutro(current: t, duration: d, outroSeconds: self.skipOutroSeconds, alreadySkipped: self.didSkipOutro) {
                self.didSkipOutro = true
                if let dur = self.player.currentItem?.duration, dur.isNumeric {
                    self.player.seek(to: dur, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                return
            }
            // 观看时长：仅在实际播放时按秒累计
            if self.player.timeControlStatus == .playing {
                self.onWatchTick?()
            }
            if t.isFinite && t > 1 && t < 200000 {
                if d.isFinite && d > 30 && t > d - 5 { return }
                UserDefaults.standard.set(t, forKey: key)
            }
        }
    }

    /// 当前条目播放结束：自动切到下一集（受自动下一集开关控制）。
    private func handleItemEnded() {
        guard autoNextEnabled, hasNextEpisode else { return }
        let keepRate = rate
        playNextEpisode()
        setRate(keepRate)
        if let ep = currentEpisode { onAutoNext?(ep) }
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

    /// 预加载下一集：用 range 请求预热首个分片（0~512KB），结果交给系统 URLCache。
    func preloadNext(urlString: String) {
        guard preloadEnabled, let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        let key = urlString
        guard !preloadURLs.contains(key) else { return }
        preloadURLs = PreloadTools.evict(preloadURLs + [key])
        var req = URLRequest(url: url)
        req.setValue("bytes=0-524287", forHTTPHeaderField: "Range")
        URLSession.shared.dataTask(with: req).resume()
    }

    /// 播放本地已下载文件：复用直播路径（不记录续播进度、不参与自动下一集）。
    func loadLocal(url: URL) {
        isLive = true
        stopPlayback()
        errorText = nil
        isReady = false
        rate = 1.0
        pendingSeek = nil
        currentTime = 0
        duration = 0
        let item = AVPlayerItem(url: url)
        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                if status == .readyToPlay {
                    self.isReady = true
                    let d = item.duration.seconds
                    if d.isFinite { self.duration = d }
                    self.player.rate = Float(self.rate)
                } else if status == .failed {
                    self.errorText = "播放失败：\(item.error?.localizedDescription ?? "未知错误")"
                }
            }
        player.replaceCurrentItem(with: item)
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

    // MARK: - 媒体轨道（字幕 / 音轨）

    /// 读取 AVPlayerItem 的 asset 轨道并转为可展示列表。
    func reloadTracks(for item: AVPlayerItem) {
        var list: [MediaTrackInfo] = []
        if let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) {
            let selected = item.currentMediaSelection.selectedMediaOption(in: group)
            for (i, option) in group.options.enumerated() {
                let name = TrackTools.subtitleName(name: option.displayName, language: TrackTools.languageDisplay(option.extendedLanguageTag ?? option.locale?.languageCode ?? ""), index: i)
                let isSel = (selected === option)
                list.append(MediaTrackInfo(id: "sub-\(i)", kind: .subtitle, name: name, language: option.extendedLanguageTag ?? "", isDefault: isSel, isSelected: isSel))
            }
        }
        if let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) {
            let selected = item.currentMediaSelection.selectedMediaOption(in: group)
            for (i, option) in group.options.enumerated() {
                let name = TrackTools.audioName(name: option.displayName, language: TrackTools.languageDisplay(option.extendedLanguageTag ?? option.locale?.languageCode ?? ""), index: i)
                let isSel = (selected === option)
                list.append(MediaTrackInfo(id: "aud-\(i)", kind: .audio, name: name, language: option.extendedLanguageTag ?? "", isDefault: isSel, isSelected: isSel))
            }
        }
        tracks = list
    }

    /// 切换字幕/音轨：把第 index 条 option 选中（index < 0 表示关闭字幕）。
    func selectTrack(kind: TrackKind, index: Int) {
        guard let item = player.currentItem else { return }
        let characteristic: AVMediaCharacteristic = kind == .subtitle ? .legible : .audible
        guard let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: characteristic) else { return }
        if index < 0 {
            if kind == .subtitle { item.select(nil, in: group) }
        } else if group.options.indices.contains(index) {
            item.select(group.options[index], in: group)
        }
        let prefix = kind == .subtitle ? "sub-" : "aud-"
        tracks = tracks.map { t in
            var copy = t
            if t.id.hasPrefix(prefix) {
                let selected = t.id == "\(prefix)\(index)"
                copy = MediaTrackInfo(id: t.id, kind: t.kind, name: t.name, language: t.language, isDefault: t.isDefault, isSelected: selected)
            }
            return copy
        }
    }

    private func stopPlayback() {
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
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
    @State private var showingTracks = false
    @State private var danmakuComments: [DanmakuComment] = []
    @State private var showingDanmakuImport = false
    @State private var danmakuInput = ""
    @State private var danmakuError: String?
    @State private var showDanmakuSend = false
    @State private var danmakuSendText = ""
    @State private var danmakuLoading = false
    @State private var danmakuMessage: String?
    @AppStorage("arcane.danmaku.enabled") private var danmakuEnabled = false
    @State private var holdingSpeed = false
    /// 播放器锁定（防误触，对应 `PlayerScreenKt` 的「锁定播放器 / 解锁播放器」）。
    @State private var isLocked = false
    /// 纯滑动选集（对应 `PureSwipe`）：左右滑动切集。
    @AppStorage(PureSwipeStore.enabledKey) private var pureSwipeEnabled = true
    @State private var swipeHint: String?
    /// 外挂字幕（对应 SubSwitch）：解析后的字幕条目。
    @State private var externalCues: [SubtitleCue] = []
    @State private var secondaryCues: [SubtitleCue] = []
    @State private var subtitleFileName: String?
    @State private var showSubtitleImporter = false
    @State private var showSecondaryImporter = false
    @State private var subtitleStyle: SubtitleStyle = SubtitleStyleStore.load()
    @AppStorage(SubtitleSettings.enabledKey) private var subtitleEnabled = true
    /// 进度浮层（对应 ProgressOverlay）。
    @AppStorage("arcane.progressOverlayEnabled") private var progressOverlayEnabled = false
    /// 画中画按钮（对应 PipButton）。
    @State private var pipController: AVPictureInPictureController?
    /// 手势控制（亮度/音量提示）。
    @State private var gestureHint: String?
    @AppStorage("arcane.gestureVolumeEnabled") private var gestureVolumeEnabled = true
    @AppStorage("arcane.gestureSeekEnabled") private var gestureSeekEnabled = true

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
            if progressOverlayEnabled, !isLocked, !useVLC {
                ProgressOverlayView(player: controller.player, title: video.name + " " + episode.name)
                    .ignoresSafeArea()
            }
            if subtitleEnabled, !externalCues.isEmpty, !useVLC {
                SubtitleOverlayView(player: controller.player, cues: externalCues,
                                    secondaryCues: subtitleStyle.secondaryEnabled ? secondaryCues : [],
                                    style: subtitleStyle)
                    .ignoresSafeArea()
            }
            if danmakuEnabled, !danmakuComments.isEmpty, !useVLC {
                DanmakuOverlayView(player: controller.player, comments: danmakuComments)
                    .ignoresSafeArea()
            }
            if let error = useVLC ? vlcController.errorText : controller.errorText {
                errorOverlay(error)
            }
            if !isLocked, (useVLC ? vlcController.isReady : controller.isReady), !controller.episodes.isEmpty {
                episodeBar
            }
            if let hint = swipeHint {
                VStack {
                    Spacer()
                    Text(hint)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.6))
                        .clipShape(Capsule())
                    Spacer()
                }
                .allowsHitTesting(false)
                .task(id: hint) {
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    swipeHint = nil
                }
            }
            if let msg = danmakuMessage {
                VStack {
                    Spacer()
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.7))
                        .clipShape(Capsule())
                        .padding(.horizontal, 24)
                        .padding(.bottom, 110)
                }
                .allowsHitTesting(false)
                .task(id: msg) {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    danmakuMessage = nil
                }
            }
            if let hint = gestureHint {
                VStack {
                    Spacer()
                    Text(hint)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.6))
                        .clipShape(Capsule())
                    Spacer()
                }
                .allowsHitTesting(false)
                .task(id: hint) {
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    gestureHint = nil
                }
            }
            if isLocked {
                lockedOverlay
            }
        }
        .navigationTitle(video.name + " " + episode.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isLocked)
        .gesture(
            DragGesture(minimumDistance: 60)
                .onEnded { value in
                    guard !isLocked else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if abs(dx) > abs(dy) * 1.5 {
                        // 横向：滑动切集（PureSwipe）
                        guard pureSwipeEnabled else { return }
                        switchEpisode(delta: dx < 0 ? 1 : -1)
                    } else if abs(dy) > abs(dx) * 1.5, gestureVolumeEnabled {
                        // 纵向：音量/亮度（抽象为提示，实际系统音量由 AVPlayer 控制）
                        let action = GestureTools.volume(from: 0.5, dy: dy)
                        gestureHint = "音量 \(Int(action * 100))%"
                    }
                }
        )
        .onTapGesture(count: 2) { point in
            guard gestureSeekEnabled, !isLocked else { return }
            let w = UIScreen.main.bounds.width
            let action = GestureTools.doubleTapAction(x: point.x, screenWidth: w)
            switch action {
            case "back10":
                seekBy(-10)
                gestureHint = "后退 10 秒"
            case "forward10":
                seekBy(10)
                gestureHint = "前进 10 秒"
            case "togglePlay":
                controller.player.rate = controller.player.rate == 0 ? Float(activeRate) : 0
                gestureHint = controller.player.rate == 0 ? "暂停" : "播放"
            default: break
            }
        }
        .toolbar(content: playerToolbar)
        .onAppear {
            reloadCurrent()
        }
        .onDisappear {
            controller.stop()
            vlcController.stop()
        }
        .sheet(isPresented: $showingTracks) {
            PlayerTracksSheet(
                controller: controller,
                subtitles: controller.tracks.filter { $0.kind == .subtitle },
                audios: controller.tracks.filter { $0.kind == .audio }
            )
        }
        .sheet(isPresented: $showingDanmakuImport) {
            DanmakuImportSheet(input: $danmakuInput, errorText: danmakuError, count: danmakuComments.count, onImport: importDanmaku)
        }
        .sheet(isPresented: $showDanmakuSend) {
            DanmakuSendSheet(text: $danmakuSendText) { text in
                sendDanmaku(text)
            }
        }
        .fileImporter(isPresented: $showSubtitleImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            guard let urls = try? result.get(), let url = urls.first else { return }
            loadSubtitleFile(url)
        }
        .fileImporter(isPresented: $showSecondaryImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            guard let urls = try? result.get(), let url = urls.first else { return }
            loadSecondarySubtitleFile(url)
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
            guard modPrefs.longPressSpeed, !isLocked else { return }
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
            AVPlayerViewControllerRepresentable(player: controller.player, aspectMode: AspectMode.from(modPrefs.aspectMode))
                .ignoresSafeArea()
        }
    }

    @ToolbarContentBuilder
    private func playerToolbar() -> some ToolbarContent {
        if !isLocked {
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
                    Button {
                        showingTracks = true
                    } label: {
                        Text("字幕 / 音轨")
                    }
                    Button {
                        showSubtitleImporter = true
                    } label: {
                        Text("加载主字幕…")
                    }
                    Button {
                        showSecondaryImporter = true
                    } label: {
                        Text("加载第二字幕…")
                    }
                    Toggle("显示第二字幕", isOn: Binding(
                        get: { subtitleStyle.secondaryEnabled },
                        set: { subtitleStyle.secondaryEnabled = $0; SubtitleStyleStore.save(subtitleStyle) }
                    ))
                    Toggle("外挂字幕显示", isOn: $subtitleEnabled)
                    Toggle("进度浮层", isOn: $progressOverlayEnabled)
                    Toggle("双击快进/快退", isOn: $gestureSeekEnabled)
                    Toggle("上下滑调音量", isOn: $gestureVolumeEnabled)
                    if !externalCues.isEmpty {
                        Button("移除外挂字幕（\(subtitleFileName ?? "")）") {
                            externalCues = []
                            subtitleFileName = nil
                        }
                    }
                    Button {
                        danmakuEnabled.toggle()
                        DanmakuSettings.enabled = danmakuEnabled
                    } label: {
                        Text("弹幕：" + (danmakuEnabled ? "开（\(danmakuComments.count) 条）" : "关"))
                    }
                    Button(danmakuLoading ? "正在加载弹幕…" : "从弹幕 API 加载") {
                        Task { await loadDanmakuFromAPI() }
                    }
                    Button("加载弹幕…（粘贴）") { showingDanmakuImport = true }
                    if danmakuEnabled {
                        Button("发送弹幕…") { showDanmakuSend = true }
                    }
                    Button("播放信息") { showingInfo = true }
                    Divider()
                    Button {
                        isLocked = true
                    } label: {
                        Label("锁定播放器", systemImage: "lock.fill")
                    }
                    Divider()
                    if MiniPlayerTools.pipAvailable(
                        systemSupported: AVPictureInPictureController.isPictureInPictureSupported(),
                        hasURL: !episode.url.isEmpty, isLive: false) {
                        Button("画中画") { togglePip() }
                    }
                    if CastingTools.canCast(url: episode.url) {
                        Menu("投屏到电视") {
                            // AVRoutePickerView 提供系统 AirPlay/DLNA 设备选择
                            CastingPickerView(tintColor: .white)
                                .frame(width: 220, height: 44)
                        }
                    }
                    Menu("选集") {
                        Button("上一集") { switchEpisode(delta: -1) }
                            .disabled(!canSwitch(delta: -1))
                        Button("下一集") { switchEpisode(delta: 1) }
                            .disabled(!canSwitch(delta: 1))
                        Toggle("左右滑动切集", isOn: $pureSwipeEnabled)
                    }
                } label: {
                    Text(String(format: "%.2gx", activeRate))
                }
            }
        }
    }

    /// 当前线路剧集列表。
    private var currentEpisodes: [CmsEpisode] { controller.episodes }

    private func canSwitch(delta: Int) -> Bool {
        let target = controller.currentEpisodeIndex + delta
        return target >= 0 && target < currentEpisodes.count
    }

    /// 切集（供选集按钮与滑动共用）。
    private func switchEpisode(delta: Int) {
        let target = controller.currentEpisodeIndex + delta
        guard let ep = PureSwipeTools.episode(at: target, in: currentEpisodes) else { return }
        playEpisode(ep, index: target)
        swipeHint = "\(ep.name)"
    }

    /// 播放指定剧集（统一选集条、滑动、切集按钮的播放逻辑）。
    private func playEpisode(_ ep: CmsEpisode, index: Int) {
        appState.recordWatch(video: video, episode: ep)
        controller.stop()
        vlcController.stop()
        if useVLC {
            let raw = ep.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
            if let u = URL(string: normalized) { vlcController.load(url: u) }
        } else {
            controller.load(video: video, episode: ep, episodeIndex: index)
        }
    }

    /// 锁定态：一层透明遮罩拦截所有触摸，只保留「解锁」按钮。
    private var lockedOverlay: some View {
        ZStack {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}
            VStack {
                HStack {
                    Spacer()
                    Button {
                        isLocked = false
                    } label: {
                        Label("解锁", systemImage: "lock.open.fill")
                            .font(.footnote.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.6))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .padding(.trailing, 16)
                    .padding(.top, 10)
                }
                Spacer()
                Text("已锁定 · 点击右上角解锁")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.bottom, 16)
            }
        }
    }

    private func applyRate(_ r: Double) {
        controller.setRate(r)
        vlcController.setRate(r)
    }

    /// 从头重播当前集并自动播放（对应全屏选集条左侧的重播按钮；画中画小窗里没有这个按钮）。
    private func replayCurrent() {
        if useVLC {
            vlcController.seek(to: 0)
            vlcController.play()
        } else {
            controller.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            controller.player.play()
            controller.setRate(activeRate)
        }
        // 清掉这一集的续播进度记录，避免之后退出重进又回到旧位置。
        let raw = episode.url.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(0, forKey: "arcane.progress." + raw)
        swipeHint = "从头播放"
    }

    /// 相对跳转（双击前进/后退）：统一 AVPlayer 与 VLC。
    private func seekBy(_ delta: Double) {
        if useVLC {
            let t = GestureTools.seekTime(current: vlcController.time, delta: delta, duration: vlcController.duration)
            vlcController.seek(to: t)
        } else {
            let t = GestureTools.seekTime(current: controller.currentTime, delta: delta, duration: controller.duration)
            let target = CMTime(seconds: t, preferredTimescale: 600)
            controller.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    /// 切换画中画（PipButton）。
    private func togglePip() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        if pipController == nil, let layer = controller.player.currentItem != nil ? (AVPlayerLayer()) : nil {
            layer.player = controller.player
            pipController = AVPictureInPictureController(playerLayer: layer)
        }
        guard let pip = pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
    }

    /// 发送本地弹幕：把当前时间点的弹幕插入列表（本地即时显示）。
    private func sendDanmaku(_ text: String) {
        let t = controller.currentTime
        let nextId = (danmakuComments.map { $0.id }.max() ?? 0) + 1
        let comment = DanmakuComment(id: nextId, time: t, mode: 1, color: 0xFFFFFF, text: text, fontSize: 25)
        danmakuComments.append(comment)
        danmakuComments.sort { $0.time < $1.time }
        danmakuEnabled = true
        danmakuSendText = ""
        swipeHint = "已发送：\(text)"
    }

    /// 导入第二字幕。
    private func loadSecondarySubtitleFile(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let cues = SubtitleParser.parse(text)
        if cues.isEmpty { swipeHint = "第二字幕无法解析"; return }
        secondaryCues = cues
        subtitleStyle.secondaryEnabled = true
        SubtitleStyleStore.save(subtitleStyle)
        swipeHint = "已加载第二字幕 \(cues.count) 条"
    }

    /// 从文件导入外挂字幕（SRT/VTT/ASS）。
    private func loadSubtitleFile(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            swipeHint = "字幕文件读取失败"
            return
        }
        let cues = SubtitleParser.parse(text)
        if cues.isEmpty {
            swipeHint = "无法解析该字幕（支持 SRT / VTT / ASS）"
            return
        }
        externalCues = cues
        subtitleFileName = url.lastPathComponent
        subtitleEnabled = true
        swipeHint = "已加载 \(cues.count) 条字幕 · \(url.lastPathComponent)"
    }

    private func importDanmaku() {
        let parsed = DanmakuParser.parse(danmakuInput)
        if parsed.isEmpty {
            danmakuError = "没有解析出弹幕（支持 B 站 XML 或 JSON 数组）"
            return
        }
        danmakuComments = parsed
        danmakuError = nil
        danmakuEnabled = true
        DanmakuSettings.enabled = true
        showingDanmakuImport = false
    }

    /// 从设置里的弹幕 API 模板拉取当前片名/集号的弹幕（对应弹幕 API 配置）。
    @MainActor
    private func loadDanmakuFromAPI() async {
        guard !danmakuLoading else { return }
        let template = DanmakuSettings.apiTemplate
        guard let url = DanmakuTools.apiURL(template: template, name: video.name, episode: episode.name) else {
            danmakuMessage = "请先在「界面与功能 → 弹幕显示」填写弹幕 API 模板地址（支持 {name} 与 {episode}）"
            return
        }
        danmakuLoading = true
        defer { danmakuLoading = false }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            req.setValue(CmsClient.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                danmakuMessage = "弹幕接口返回 HTTP \(http.statusCode)"
                return
            }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let parsed = DanmakuParser.parse(text)
            if parsed.isEmpty {
                danmakuMessage = "弹幕接口返回的内容无法解析（需要 XML 或 JSON）"
                return
            }
            danmakuComments = parsed
            danmakuEnabled = true
            DanmakuSettings.enabled = true
            danmakuMessage = "已加载 \(parsed.count) 条弹幕"
        } catch {
            danmakuMessage = "弹幕加载失败：\(CmsClient.friendly(error))"
        }
    }

    private func reloadCurrent() {
        let idx = video.episodes.firstIndex(where: { $0.contains(episode) }) ?? 0
        appState.recordWatch(video: video, episode: episode)
        // 把 mod 偏好同步给播放控制器
        controller.autoNextEnabled = modPrefs.autoNextEpisode
        controller.skipIntroSeconds = Double(modPrefs.skipIntroSeconds)
        controller.skipOutroSeconds = Double(modPrefs.skipOutroSeconds)
        controller.onAutoNext = { ep in
            appState.recordWatch(video: video, episode: ep)
        }
        controller.onWatchTick = {
            appState.addWatchDuration(seconds: 1, video: video)
        }
        controller.preloadEnabled = modPrefs.preloadEnabled
        controller.stop()
        vlcController.stop()
        if useVLC {
            vlcController.load(url: playbackURL)
        } else {
            controller.load(video: video, episode: episode, episodeIndex: idx)
        }
        // 预加载下一集
        if let nextIdx = PreloadTools.nextIndex(current: idx, count: video.episodes.first?.count ?? 0),
           let nextEp = video.episodes.first?[nextIdx] {
            controller.preloadNext(urlString: nextEp.url)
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
                    // 重播按钮（beta133）：在选集左边，样式与选集胶囊一致，小窗/画中画里不显示。
                    Button {
                        replayCurrent()
                    } label: {
                        Text("重播")
                            .font(.caption)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.55))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("从头重播当前集")
                    ForEach(Array(controller.episodes.enumerated()), id: \.offset) { idx, ep in
                        Button {
                            playEpisode(ep, index: idx)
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

/// 字幕 / 音轨选择面板（对应 `PlayerScreenKt` 的字幕/音轨菜单）。
struct PlayerTracksSheet: View {
    @ObservedObject var controller: PlayerController
    let subtitles: [MediaTrackInfo]
    let audios: [MediaTrackInfo]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("字幕") {
                    if subtitles.isEmpty {
                        Text("该片源没有可选字幕轨道").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(subtitles.enumerated()), id: \.offset) { idx, track in
                            Button {
                                controller.selectTrack(kind: .subtitle, index: idx)
                            } label: {
                                HStack {
                                    Text(track.name).foregroundStyle(.primary)
                                    Spacer()
                                    if track.isSelected {
                                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("音轨") {
                    if audios.isEmpty {
                        Text("该片源只有默认音轨").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(audios.enumerated()), id: \.offset) { idx, track in
                            Button {
                                controller.selectTrack(kind: .audio, index: idx)
                            } label: {
                                HStack {
                                    Text(track.name).foregroundStyle(.primary)
                                    Spacer()
                                    if track.isSelected {
                                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("字幕与音轨")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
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
    var aspectMode: AspectMode = .fit

    private func gravity(for mode: AspectMode) -> AVLayerVideoGravity {
        switch mode {
        case .fit: return .resizeAspect
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        }
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.showsPlaybackControls = true
        vc.allowsPictureInPicturePlayback = true
        vc.updatesNowPlayingInfoCenter = true
        vc.entersFullScreenWhenPlaybackBegins = false
        vc.videoGravity = gravity(for: aspectMode)
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
        let g = gravity(for: aspectMode)
        if uiViewController.videoGravity != g {
            uiViewController.videoGravity = g
        }
    }
}

private extension CmsEpisode {
    func contains(_ other: CmsEpisode) -> Bool {
        name == other.name && url == other.url
    }
}
