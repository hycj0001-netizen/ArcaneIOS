import Foundation

/// 字幕样式（对应 `PlaybackTracksKt` / `DanmakuColorSettingsKt` 的字幕外观设置）。
struct SubtitleStyle: Codable {
    var textColorHex: String = "FFFFFF"
    var backgroundColorHex: String = "000000"
    var backgroundOpacity: Double = 0.55
    var fontSize: Double = 18
    var bold: Bool = true
    var secondaryEnabled: Bool = false
    var secondarySize: Double = 15

    static let key = "arcane.subtitle.style.v1"
}

/// 颜色工具（ARGB/RGB 十六进制解析，纯逻辑可单测）。
enum HexColorTools {
    static func components(_ hex: String) -> (r: Double, g: Double, b: Double) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if s.count == 8 { s = String(s.dropFirst(2)) } // ARGB -> RGB
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return (1, 1, 1) }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    static func isValid(_ hex: String) -> Bool {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let candidate = s.count == 8 ? String(s.dropFirst(2)) : s
        guard candidate.count == 6, let _ = UInt32(candidate, radix: 16) else { return false }
        return true
    }
}

/// 双字幕纯逻辑（主字幕 + 第二字幕的显示组合）。
enum DualSubtitleTools {
    /// 主/次字幕活跃条目组合（次字幕在时间上可能不同步，各自独立匹配）。
    static func combine(primary: [SubtitleCue], secondary: [SubtitleCue], at time: Double) -> [(cue: SubtitleCue, isSecondary: Bool)] {
        var out: [(SubtitleCue, Bool)] = []
        for c in SubtitleParser.active(primary, at: time) { out.append((c, false)) }
        for c in SubtitleParser.active(secondary, at: time) { out.append((c, true)) }
        return out
    }

    /// 次字幕偏移（秒）：用于对齐不同语言的字幕时间轴。
    static func applyOffset(_ cues: [SubtitleCue], offset: Double) -> [SubtitleCue] {
        cues.map { SubtitleCue(id: $0.id, start: $0.start + offset, end: $0.end + offset, text: $0.text) }
    }
}

/// 字幕样式持久化。
enum SubtitleStyleStore {
    static func load() -> SubtitleStyle {
        guard let data = UserDefaults.standard.data(forKey: SubtitleStyle.key),
              let s = try? JSONDecoder().decode(SubtitleStyle.self, from: data) else { return SubtitleStyle() }
        return s
    }
    static func save(_ style: SubtitleStyle) {
        if let data = try? JSONEncoder().encode(style) { UserDefaults.standard.set(data, forKey: SubtitleStyle.key) }
    }
}
