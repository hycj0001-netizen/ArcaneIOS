import Foundation

/// 换线跟随（对应 `LineFollow`）：记住某影片上次用的线路名，详情页默认选中它。
enum LineFollowStore {
    static let key = "arcane.lineFollow.v1"

    private static func loadMap() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
    }

    static func lineName(siteKey: String, videoId: String) -> String? {
        loadMap()[siteKey + "|" + videoId]
    }

    static func remember(siteKey: String, videoId: String, lineName: String) {
        var map = loadMap()
        map[siteKey + "|" + videoId] = lineName
        UserDefaults.standard.set(map, forKey: key)
    }

    static func clear(siteKey: String, videoId: String) {
        var map = loadMap()
        map.removeValue(forKey: siteKey + "|" + videoId)
        UserDefaults.standard.set(map, forKey: key)
    }
}

/// 线路徽章（对应 `LineBadge` / `LineBadgeText`）：根据线路名推断清晰度/特性标签。
enum LineBadge {
    static func badge(for lineName: String) -> String? {
        let n = lineName.lowercased()
        if n.contains("4k") || n.contains("2160") { return "4K" }
        if n.contains("hdr") { return "HDR" }
        if n.contains("dovi") || n.contains("dv") { return "DV" }
        if n.contains("1080") || n.contains("蓝光") || n.contains("bd") || n.contains("fhd") { return "蓝光" }
        if n.contains("720") || n.contains("hd") { return "高清" }
        if n.contains("m3u8") || n.contains("hls") { return "HLS" }
        if n.contains("mp4") { return "MP4" }
        if n.contains("网盘") || n.contains("网") { return "网盘" }
        return nil
    }
}
