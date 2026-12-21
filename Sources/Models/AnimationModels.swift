import Foundation

/// 播放进出场动画样式（对应 `AnimStyle` / `playback_anim_style`）。
enum PlaybackAnimStyle: String, CaseIterable, Identifiable {
    case none
    case fade
    case slide
    case scale

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "无"
        case .fade: return "淡入淡出"
        case .slide: return "滑动"
        case .scale: return "缩放"
        }
    }

    static func from(_ raw: String) -> PlaybackAnimStyle {
        PlaybackAnimStyle(rawValue: raw) ?? .fade
    }
}

/// 导航淡入淡出（对应 `NavFade` / `navFade`）。
enum NavFadeMode: String, CaseIterable, Identifiable {
    case standard
    case subtle
    case none

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "标准"
        case .subtle: return "轻微"
        case .none: return "关闭"
        }
    }

    static func from(_ raw: String) -> NavFadeMode {
        NavFadeMode(rawValue: raw) ?? .standard
    }
}

/// 动画偏好纯逻辑（可单测）。
enum AnimationTools {
    /// 动画时长（秒）：无 0，淡入 0.25，滑动 0.3，缩放 0.2。
    static func duration(_ style: PlaybackAnimStyle) -> Double {
        switch style {
        case .none: return 0
        case .fade: return 0.25
        case .slide: return 0.3
        case .scale: return 0.2
        }
    }

    /// 导航淡入淡出强度（0~1）。
    static func fadeIntensity(_ mode: NavFadeMode) -> Double {
        switch mode {
        case .standard: return 1.0
        case .subtle: return 0.5
        case .none: return 0
        }
    }
}

/// 动画偏好持久化（UserDefaults）。
enum AnimationPrefs {
    static let animKey = "arcane.mod.playback_anim_style"
    static let navKey = "arcane.mod.navFade"
    static let exitKey = "arcane.mod.exitBypass"

    static var playbackStyle: PlaybackAnimStyle {
        get { PlaybackAnimStyle.from(UserDefaults.standard.string(forKey: animKey) ?? "fade") }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: animKey) }
    }
    static var navFade: NavFadeMode {
        get { NavFadeMode.from(UserDefaults.standard.string(forKey: navKey) ?? "standard") }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: navKey) }
    }
    static var smoothExit: Bool {
        get { UserDefaults.standard.bool(forKey: exitKey) }
        set { UserDefaults.standard.set(newValue, forKey: exitKey) }
    }
}
