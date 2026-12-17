import Foundation

/// 播放内核选择（M2）：对应原 APK 的 EXO / MPV 双内核切换。
///
/// - `.native`：AVPlayer（HLS m3u8 / MP4 / MOV），硬解、省电、支持 AirPlay/画中画。
/// - `.vlc`：MobileVLCKit（libvlc），覆盖 MKV / FLV / AVI / TS / RMVB 等封装与更多编码。
/// - `.auto`：按 URL 后缀自动选：m3u8/mp4/mov/m4v 走 AVPlayer，其余走 VLC。
enum PlaybackEngine: String, CaseIterable, Identifiable {
    case auto
    case native
    case vlc

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动"
        case .native: return "AVPlayer"
        case .vlc: return "VLC"
        }
    }

    private static let avPlayerExtensions: Set<String> = ["m3u8", "mp4", "mov", "m4v"]

    /// 根据地址决定实际使用哪个内核。
    func resolve(for url: URL) -> PlaybackEngine {
        switch self {
        case .native, .vlc:
            return self
        case .auto:
            let ext = url.pathExtension.lowercased()
            if Self.avPlayerExtensions.contains(ext) { return .native }
            // HLS 的 m3u8 可能带查询参数，pathExtension 仍能取到；无后缀的流按 AVPlayer 尝试
            if ext.isEmpty { return .native }
            return .vlc
        }
    }
}

/// 播放内核能力探测：VLC 是否真的链接进了 App。
enum PlaybackCapabilities {
    static var hasVLC: Bool {
        #if canImport(MobileVLCKit)
        return true
        #else
        return false
        #endif
    }

    /// 给播放页用的可用内核列表（不含 auto）。
    static var availableEngines: [PlaybackEngine] {
        hasVLC ? [.native, .vlc] : [.native]
    }
}
