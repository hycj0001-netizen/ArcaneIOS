import Foundation

/// 全局主题（对应 `ThemeUtil` / `ModPrefs.global_theme` / `LibraryScreensKt` 的「主题」）。
/// 颜色值以 ARGB 十六进制保存，便于纯逻辑测试；SwiftUI 层通过 `Color(argb:)` 取色。
enum ArcaneTheme: String, CaseIterable, Identifiable {
    case obsidian
    case light
    case iceWhite
    case vivid

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .obsidian: return "黑曜石"
        case .light: return "浅色"
        case .iceWhite: return "冰白"
        case .vivid: return "炫彩"
        }
    }

    var isLight: Bool {
        self == .light || self == .iceWhite
    }

    /// 主题主色（ARGB）。
    var accentARGB: UInt32 {
        switch self {
        case .obsidian: return 0xFF4ACF8C
        case .light: return 0xFF3373F2
        case .iceWhite: return 0xFF1A8CCC
        case .vivid: return 0xFFF2598C
        }
    }

    /// 主题背景色（ARGB）。
    var backgroundARGB: UInt32 {
        switch self {
        case .obsidian: return 0xFF12141A
        case .light: return 0xFFF7F7FA
        case .iceWhite: return 0xFFEDF5FA
        case .vivid: return 0xFF1F0F1F
        }
    }

    /// 卡片表面色（ARGB）。
    var surfaceARGB: UInt32 {
        switch self {
        case .obsidian: return 0xFF212429
        case .light: return 0xFFFFFFFF
        case .iceWhite: return 0xFFFFFFFF
        case .vivid: return 0xFF331A33
        }
    }

    static func from(_ raw: String) -> ArcaneTheme {
        ArcaneTheme(rawValue: raw) ?? .obsidian
    }
}
