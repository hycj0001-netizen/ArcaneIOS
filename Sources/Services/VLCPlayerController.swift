import Foundation
import SwiftUI
import UIKit
import Combine
#if canImport(MobileVLCKit)
import MobileVLCKit
#endif

/// M2 解码内核：MobileVLCKit（libvlc）封装。
///
/// 原 APK 用 libmpv.so + FFmpeg 播放 MKV/FLV/AVI/TS 等封装；iOS 侧 AVPlayer 只原生支持
/// HLS/MP4，因此这里接入 VLCKit 作为"万能解码"后备内核（LGPL v2.1，见 Podfile）。
/// 依赖：CocoaPods `MobileVLCKit`，由 `pod install` 生成 workspace。
final class VLCPlayerController: NSObject, ObservableObject {
    @Published var isPlaying = false
    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var rate: Double = 1.0
    @Published var errorText: String?
    @Published var isReady = false

    #if canImport(MobileVLCKit)
    let player = VLCMediaPlayer()

    override init() {
        super.init()
        player.delegate = self
    }

    func load(url: URL, headers: [String: String] = [:]) {
        errorText = nil
        isReady = false
        time = 0
        duration = 0
        rate = 1.0
        let media = VLCMedia(url: url)
        if let ua = headers["User-Agent"], !ua.isEmpty {
            media.addOption(":http-user-agent=\(ua)")
        }
        player.media = media
        player.play()
        isPlaying = true
    }

    func togglePlay() {
        if player.isPlaying { player.pause() } else { player.play() }
        isPlaying = player.isPlaying
    }

    /// 从头重播用：恢复播放（已暂停时继续播放）。
    func play() {
        player.play()
        isPlaying = true
    }

    func setRate(_ r: Double) {
        rate = r
        player.rate = Float(r)
    }

    func seek(to seconds: Double) {
        player.time = VLCTime(int: Int32(seconds * 1000))
    }

    func stop() {
        player.stop()
        isPlaying = false
        isReady = false
    }
    #else
    override init() {
        super.init()
    }

    func load(url: URL, headers: [String: String] = [:]) {
        errorText = "当前构建未集成 MobileVLCKit（Podfile 未执行 pod install），仅支持 AVPlayer 可播的 HLS/MP4"
    }

    func togglePlay() {}
    func play() {}
    func setRate(_ r: Double) {}
    func seek(to seconds: Double) {}
    func stop() {}
    #endif
}

#if canImport(MobileVLCKit)
extension VLCPlayerController: VLCMediaPlayerDelegate {
    func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            switch self.player.state {
            case .playing:
                self.isPlaying = true
                self.isReady = true
            case .paused:
                self.isPlaying = false
            case .stopped, .ended:
                self.isPlaying = false
            case .error:
                self.errorText = "VLC 播放失败：不支持的流或网络错误"
            default:
                break
            }
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.time = Double(self.player.time.intValue) / 1000.0
            if let media = self.player.media {
                self.duration = Double(media.length.intValue) / 1000.0
            }
        }
    }
}
#endif

/// 承载 VLC 渲染画面的 UIView（drawable）。
final class VLCVideoView: UIView {
    #if canImport(MobileVLCKit)
    var player: VLCMediaPlayer? {
        didSet { player?.drawable = self }
    }
    #endif
}

/// 用 MobileVLCKit 播放任意封装格式的 SwiftUI 视图（M2 后备内核）。
/// 不在此处 load，播放由 PlayerView 统一控制（避免 SwiftUI 刷新时重复加载）。
struct VLCPlayerView: UIViewControllerRepresentable {
    let controller: VLCPlayerController

    func makeUIViewController(context: Context) -> VLCPlayerHostController {
        let vc = VLCPlayerHostController()
        vc.controller = controller
        return vc
    }

    func updateUIViewController(_ uiViewController: VLCPlayerHostController, context: Context) {
        uiViewController.controller = controller
    }
}

final class VLCPlayerHostController: UIViewController {
    var controller: VLCPlayerController?
    private var videoView: VLCVideoView?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let v = VLCVideoView()
        v.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            v.topAnchor.constraint(equalTo: view.topAnchor),
            v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        videoView = v
        #if canImport(MobileVLCKit)
        v.player = controller?.player
        #endif
    }
}
