import Foundation

/// 热搜榜（对应 `BrowseScreensKt` 的「热搜榜」）：按搜索历史词频排序。
enum HotSearchTools {
    /// 从搜索历史聚合热搜词（按出现次数降序，取前 N）。
    static func topKeywords(from history: [SearchHistoryEntry], limit: Int = 8) -> [(keyword: String, count: Int)] {
        var counts: [String: Int] = [:]
        for entry in history {
            let k = entry.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !k.isEmpty else { continue }
            counts[k, default: 0] += 1
        }
        return counts.sorted { a, b in
            if a.value == b.value { return a.key < b.key }
            return a.value > b.value
        }.prefix(limit).map { (keyword: $0.key, count: $0.value) }
    }

    /// 热搜展示文案（出现多次显示「热」）。
    static func badge(_ count: Int) -> String {
        count >= 3 ? "热" : ""
    }
}
