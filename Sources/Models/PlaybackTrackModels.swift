import Foundation

/// 播放器媒体轨道（对应 `PlayerScreenKt` 的字幕/音轨/线路切换）。
enum TrackKind: String, Codable {
    case audio
    case subtitle

    var title: String { self == .audio ? "音轨" : "字幕" }
}

struct MediaTrackInfo: Identifiable, Hashable {
    let id: String
    let kind: TrackKind
    let name: String
    let language: String
    let isDefault: Bool
    let isSelected: Bool
}

/// 轨道列表处理纯逻辑（不依赖 AVFoundation，可单测）。
enum TrackTools {
    /// 音轨名称回退：空名称用语言或「音轨 N」。
    static func audioName(name: String, language: String, index: Int) -> String {
        if !name.isEmpty { return name }
        if !language.isEmpty { return language }
        return "音轨 \(index + 1)"
    }

    /// 字幕名称回退：空名称用语言或「字幕 N」；首条空字幕标识为「关闭字幕」。
    static func subtitleName(name: String, language: String, index: Int) -> String {
        if !name.isEmpty { return name }
        if !language.isEmpty { return language }
        return "字幕 \(index + 1)"
    }

    /// 媒体轨道选择状态（是否选中）。
    static func isSelected(selectedIndex: Int, index: Int) -> Bool {
        selectedIndex >= 0 && selectedIndex == index
    }

    /// 音轨切换：选择第 index 条轨道（越界返回 nil）。
    static func nextSelectedIndex(current: Int, candidate: Int, count: Int) -> Int? {
        guard candidate >= 0 && candidate < count else { return nil }
        return candidate
    }

    /// 语言码可读化（zh/en/ja/ko 等常见码）。
    static func languageDisplay(_ code: String) -> String {
        let c = code.lowercased()
        if c.hasPrefix("zh") || c == "chi" || c == "zho" || c == "chs" || c == "cht" { return "中文" }
        if c.hasPrefix("en") || c == "eng" { return "英文" }
        if c.hasPrefix("ja") || c == "jpn" { return "日文" }
        if c.hasPrefix("ko") || c == "kor" { return "韩文" }
        if c.hasPrefix("es") { return "西班牙文" }
        if c.hasPrefix("fr") { return "法文" }
        if c.hasPrefix("de") { return "德文" }
        return code
    }
}
