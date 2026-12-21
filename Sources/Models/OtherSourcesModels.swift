import Foundation

/// 同片其它站源（对应 `DetailAndPersonKt` 的「查找可播放站源 / 其它站源」）。
enum OtherSourcesTools {
    /// 从全部搜索结果里筛出「同名影片且来自不同站源」的条目。
    static func sameTitleDifferentSite(results: [CmsVideo], current: CmsVideo) -> [CmsVideo] {
        let normalized: (String) -> String = { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        let title = normalized(current.name)
        return results.filter { normalized($0.name) == title && $0.siteKey != current.siteKey }
    }

    /// 按站源分组展示（站源 key → 影片）。
    static func groupBySite(_ videos: [CmsVideo]) -> [(siteKey: String, videos: [CmsVideo])] {
        var buckets: [String: [CmsVideo]] = [:]
        for v in videos { buckets[v.siteKey, default: []].append(v) }
        return buckets.keys.sorted().map { ($0, buckets[$0] ?? []) }
    }

    /// 该影片是否值得搜索其它站源（有片名且无可用剧集时提示）。
    static func shouldPrompt(name: String, episodeCount: Int) -> Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && episodeCount == 0
    }
}
