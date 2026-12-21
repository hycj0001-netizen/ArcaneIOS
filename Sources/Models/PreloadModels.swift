import Foundation

/// 预加载（对应 `PreloadSettings` / `preload_master`）：提前缓存下一集地址。
enum PreloadTools {
    /// 下一集索引；最后一集返回 nil。
    static func nextIndex(current: Int, count: Int) -> Int? {
        let n = current + 1
        return n >= 0 && n < count ? n : nil
    }

    /// 预加载 URL 缓存键。
    static func cacheKey(_ url: String) -> String {
        "arcane.preload." + url
    }

    /// 是否值得预加载（有下一集、开关开启、非直播）。
    static func shouldPreload(enabled: Bool, hasNext: Bool, isLive: Bool) -> Bool {
        enabled && hasNext && !isLive
    }

    /// 缓存容量上限（条）：默认 3。
    static let maxCached = 3

    /// 缓存淘汰：超出上限时移除最早的（FIFO）。
    static func evict(_ keys: [String], max: Int = maxCached) -> [String] {
        guard keys.count > max else { return keys }
        return Array(keys.suffix(max))
    }
}

/// 图片保护（对应 `ImageGuard`）：封面 URL 合法性校验，防止非法 scheme。
enum ImageGuard {
    /// 封面 URL 是否安全可加载（http/https/file；拒绝 data/javascript 等）。
    static func isSafe(_ raw: String) -> Bool {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https" || scheme == "file"
    }

    /// 规范化：协议相对 // 补 https；不安全返回 ""。
    static func normalize(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("//") { return "https:" + s }
        return isSafe(s) ? s : ""
    }
}
