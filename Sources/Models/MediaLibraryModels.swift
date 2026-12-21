import Foundation

/// 海报展示模式（对应 `PosterMode` / `PosterPetal` / `PosterCaptionFix`）。
enum PosterStyle: String, CaseIterable, Identifiable {
    case rectangle
    case rounded
    case petal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .rectangle: return "方形"
        case .rounded: return "圆角"
        case .petal: return "花瓣"
        }
    }

    /// 圆角半径（用于 PosterImage 裁剪）。
    var cornerRadius: CGFloat {
        switch self {
        case .rectangle: return 2
        case .rounded: return 8
        case .petal: return 20
        }
    }

    static func from(_ raw: String) -> PosterStyle {
        PosterStyle(rawValue: raw) ?? .rounded
    }
}

/// 媒体库分组方式（对应 `MediaLibrary`）。
enum MediaLibraryGroup: String, CaseIterable, Identifiable {
    case site
    case year
    case type

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .site: return "按站源"
        case .year: return "按年份"
        case .type: return "按类型"
        }
    }
}

/// 媒体库纯逻辑（对应 `MediaLibrary` / `MediaLibraryPosterFill`）：把收藏 + 历史里的影片去重聚合。
enum MediaLibraryTools {
    /// 去重合并：先收藏（在前），再历史；按 siteKey|id 判重。
    static func merge(favorites: [CmsVideo], history: [WatchHistoryItem]) -> [CmsVideo] {
        var seen = Set<String>()
        var out: [CmsVideo] = []
        for v in favorites {
            let key = v.siteKey + "|" + v.id
            if seen.insert(key).inserted { out.append(v) }
        }
        for item in history {
            let key = item.video.siteKey + "|" + item.video.id
            if seen.insert(key).inserted { out.append(item.video) }
        }
        return out
    }

    /// 按分组方式聚合（返回按分组名排序的分组）。
    static func group(_ videos: [CmsVideo], by group: MediaLibraryGroup) -> [(name: String, videos: [CmsVideo])] {
        let keyFn: (CmsVideo) -> String
        switch group {
        case .site: keyFn = { $0.siteKey }
        case .year: keyFn = { $0.year.isEmpty ? "未知年份" : $0.year }
        case .type: keyFn = { $0.typeName.isEmpty ? "未分类" : $0.typeName }
        }
        var buckets: [String: [CmsVideo]] = [:]
        for v in videos {
            buckets[keyFn(v), default: []].append(v)
        }
        return buckets.keys.sorted().map { ($0, buckets[$0] ?? []) }
    }

    /// 海报填充策略：标题过长时截断（标题修复 PosterCaptionFix）。
    static func caption(_ name: String, maxLength: Int = 12) -> String {
        let s = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count > maxLength else { return s }
        return String(s.prefix(maxLength - 1)) + "…"
    }
}
