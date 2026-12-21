import Foundation

/// 追剧条目（对应 `HomeScreenKt` 的「最近追剧 / 追剧模块」与 `WatchLibraryScreensKt` 的追剧管理）。
struct TrackedShow: Codable, Identifiable, Hashable {
    let video: CmsVideo
    let addedAt: Date
    /// 上次记录的集数（当前线路）与备注（如「更新至12集」）。
    var lastEpisodeCount: Int
    var lastRemark: String
    var lastCheckedAt: Date
    /// 最近一次刷新是否发现新集/备注变化。
    var hasUpdate: Bool
    /// 刷新后发现的最新集数（未刷新时等于 lastEpisodeCount）。
    var latestEpisodeCount: Int
    var latestRemark: String

    var id: String { video.siteKey + "|" + video.id }
}

/// 追剧纯逻辑（不依赖网络与存储，可单测）。
enum TrackingTools {
    /// 是否剧集（多集或类型名含「剧/连续/动漫/综艺」）。
    static func isSeries(_ video: CmsVideo) -> Bool {
        let count = video.episodes.first?.count ?? 0
        if count > 1 { return true }
        let t = video.typeName
        return t.contains("剧") || t.contains("连续") || t.contains("动漫") || t.contains("综艺") || t.contains("番")
    }

    /// 当前主线路集数。
    static func episodeCount(_ video: CmsVideo) -> Int {
        video.episodes.first?.count ?? 0
    }

    /// 新建追剧条目。
    static func makeEntry(video: CmsVideo, now: Date = Date()) -> TrackedShow {
        let count = episodeCount(video)
        return TrackedShow(
            video: video, addedAt: now, lastEpisodeCount: count, lastRemark: video.remark,
            lastCheckedAt: now, hasUpdate: false, latestEpisodeCount: count, latestRemark: video.remark
        )
    }

    /// 用最新详情判断是否有更新：集数增加，或备注变化（例如「更新至12集」→「更新至13集」）。
    static func refreshed(entry: TrackedShow, latest: CmsVideo, now: Date = Date()) -> TrackedShow {
        var copy = entry
        let newCount = episodeCount(latest)
        let newRemark = latest.remark
        let countIncreased = newCount > entry.lastEpisodeCount
        let remarkChanged = !newRemark.isEmpty && newRemark != entry.lastRemark
        copy.hasUpdate = countIncreased || remarkChanged
        copy.latestEpisodeCount = newCount
        copy.latestRemark = newRemark
        copy.lastCheckedAt = now
        return copy
    }

    /// 确认已看（清除更新标记，并把基准更新到最新）。
    static func acknowledged(_ entry: TrackedShow) -> TrackedShow {
        var copy = entry
        copy.hasUpdate = false
        copy.lastEpisodeCount = entry.latestEpisodeCount
        copy.lastRemark = entry.latestRemark
        return copy
    }

    /// 更新提示文案。
    static func updateSummary(_ entry: TrackedShow) -> String {
        if !entry.hasUpdate { return entry.latestRemark.isEmpty ? "已是最新" : entry.latestRemark }
        let delta = entry.latestEpisodeCount - entry.lastEpisodeCount
        if delta > 0 { return "更新 +\(delta) 集（共 \(entry.latestEpisodeCount) 集）" }
        if !entry.latestRemark.isEmpty && entry.latestRemark != entry.lastRemark {
            return "有更新：\(entry.latestRemark)"
        }
        return "有更新"
    }
}

/// 追剧日历纯逻辑（对应 `WatchLibraryScreensKt` 的「播出日历 / 最近优先 / 最早优先」）。
enum TrackingCalendarTools {
    /// 按最后检查日期分组，返回按日期排序的分组（newestFirst 为 true 时最近在前）。
    static func groupByDay(_ entries: [TrackedShow], newestFirst: Bool = true, calendar: Calendar = .current) -> [(day: Date, entries: [TrackedShow])] {
        var buckets: [Date: [TrackedShow]] = [:]
        for e in entries {
            let day = calendar.startOfDay(for: e.lastCheckedAt)
            buckets[day, default: []].append(e)
        }
        let days = buckets.keys.sorted { newestFirst ? $0 > $1 : $0 < $1 }
        return days.map { ($0, buckets[$0] ?? []) }
    }

    /// 只保留有更新的条目。
    static func updatedOnly(_ entries: [TrackedShow]) -> [TrackedShow] {
        entries.filter { $0.hasUpdate }
    }

    /// 只保留今天检查过的条目（对应「只看今天」）。
    static func todayOnly(_ entries: [TrackedShow], now: Date = Date(), calendar: Calendar = .current) -> [TrackedShow] {
        let today = calendar.startOfDay(for: now)
        return entries.filter { $0.lastCheckedAt >= today }
    }

    /// 组合筛选：更新/今天/全部。
    static func filter(_ entries: [TrackedShow], mode: Int, now: Date = Date(), calendar: Calendar = .current) -> [TrackedShow] {
        switch mode {
        case 1: return updatedOnly(entries)
        case 2: return todayOnly(entries, now: now, calendar: calendar)
        default: return entries
        }
    }

    /// 日期标题：今天 / 昨天 / M月d日。
    static func dayTitle(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let today = calendar.startOfDay(for: now)
        if day == today { return "今天" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), day == yesterday { return "昨天" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f.string(from: day)
    }
}

/// 追剧持久化（UserDefaults JSON）。
enum TrackingStore {
    static let key = "arcane.trackedShows.v1"

    static func load() -> [TrackedShow] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([TrackedShow].self, from: data) else { return [] }
        return saved
    }

    static func save(_ list: [TrackedShow]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
