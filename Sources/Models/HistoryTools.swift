import Foundation

/// 观看历史纯逻辑（对应 `WatchLibraryScreensKt` 的「清空未收藏历史 / 批量删除」与历史条数上限）。
enum HistoryTools {
    /// 截断历史到上限条数（保留最新在前）。
    static func truncate(_ history: [WatchHistoryItem], limit: Int) -> [WatchHistoryItem] {
        guard limit > 0, history.count > limit else { return history }
        return Array(history.prefix(limit))
    }

    /// 该历史记录对应的影片是否在收藏中（按 siteKey + id 匹配）。
    static func isFavorited(_ item: WatchHistoryItem, favorites: [CmsVideo]) -> Bool {
        favorites.contains { $0.siteKey == item.video.siteKey && $0.id == item.video.id }
    }

    /// 清空未收藏的历史记录（收藏中的影片记录保留）。
    static func removingUnfavorited(_ history: [WatchHistoryItem], favorites: [CmsVideo]) -> [WatchHistoryItem] {
        history.filter { isFavorited($0, favorites: favorites) }
    }
}
