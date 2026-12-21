import Foundation

/// 纯滑动选集（对应 `PureSwipe` / `pure_swipe_episodes`）：是否开启左右滑动切集。
enum PureSwipeStore {
    static let enabledKey = "arcane.pureSwipeEnabled.v1"

    static var enabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
}

/// 滑动切集纯逻辑（不依赖 UI，可单测）。
enum PureSwipeTools {
    /// 根据滑动后的 page index 找到对应剧集；越界返回 nil。
    static func episode(at page: Int, in episodes: [CmsEpisode]) -> CmsEpisode? {
        guard page >= 0, page < episodes.count else { return nil }
        return episodes[page]
    }

    /// 剧集在列表中的下标；找不到返回 0。
    static func page(for episode: CmsEpisode, in episodes: [CmsEpisode]) -> Int {
        episodes.firstIndex { $0.name == episode.name && $0.url == episode.url } ?? 0
    }

    /// 滑动后应不应该切集：开启滑动 + 有多集 + page 有效且不同于当前。
    static func shouldSwitch(enabled: Bool, page: Int, currentPage: Int, episodeCount: Int) -> Bool {
        guard enabled, episodeCount > 1, page >= 0, page < episodeCount, page != currentPage else { return false }
        return true
    }
}
