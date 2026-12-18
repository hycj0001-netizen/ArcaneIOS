import Foundation

/// 首页推荐排序方式（对应 `HomeScreenKt` 的「推荐 / 更多」列表排序）。
enum HomeSortOrder: String, CaseIterable, Identifiable {
    case source
    case nameAsc
    case yearDesc
    case remark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .source: return "默认顺序"
        case .nameAsc: return "按名称"
        case .yearDesc: return "按年份（新→旧）"
        case .remark: return "更新优先"
        }
    }

    static func from(_ raw: String) -> HomeSortOrder {
        HomeSortOrder(rawValue: raw) ?? .source
    }
}

/// 首页推荐排序/筛选纯逻辑（不依赖网络/存储，可单测）。
enum HomeRecommendTools {
    /// 按指定方式排序；未指定（.source）时保持源站顺序。
    static func sort(_ videos: [CmsVideo], by order: HomeSortOrder) -> [CmsVideo] {
        switch order {
        case .source:
            return videos
        case .nameAsc:
            return videos.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        case .yearDesc:
            return videos.sorted { a, b in
                let ya = Int(a.year) ?? 0
                let yb = Int(b.year) ?? 0
                if ya == yb { return false }
                return ya > yb
            }
        case .remark:
            return videos.sorted { a, b in
                let ka = remarkRank(a.remark)
                let kb = remarkRank(b.remark)
                if ka == kb { return false }
                return ka > kb
            }
        }
    }

    /// 备注排序权重：更新至 N 集/第 N 集按集数；全集/完结给较大权重；其余 1；空备注 0。
    static func remarkRank(_ remark: String) -> Int {
        let r = remark.trimmingCharacters(in: .whitespacesAndNewlines)
        if r.isEmpty { return 0 }
        if r.contains("全集") || r.contains("完结") { return 100000 }
        // 「全30集」这类已完结标记：权重高于连载中的「更新至 N 集」
        if let re = try? NSRegularExpression(pattern: "全\\s*(\\d+)\\s*集"),
           let m = re.firstMatch(in: r, range: NSRange(r.startIndex..., in: r)),
           m.numberOfRanges > 1,
           let range = Range(m.range(at: 1), in: r),
           let n = Int(r[range]) {
            return 100000 + n
        }
        if let re = try? NSRegularExpression(pattern: "更新至\\s*(\\d+)"),
           let m = re.firstMatch(in: r, range: NSRange(r.startIndex..., in: r)),
           m.numberOfRanges > 1,
           let range = Range(m.range(at: 1), in: r),
           let n = Int(r[range]) {
            return n
        }
        if let n = EpisodeNameTools.number(from: r) { return n }
        return 1
    }

    /// 按名称关键字过滤（不区分大小写）。
    static func filter(_ videos: [CmsVideo], keyword: String) -> [CmsVideo] {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !k.isEmpty else { return videos }
        return videos.filter { $0.name.lowercased().contains(k) }
    }
}
