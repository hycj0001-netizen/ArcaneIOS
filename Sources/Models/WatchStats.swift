import Foundation

/// 观看历史条目（放在 Models 层，便于纯逻辑测试与备份编解码）。
struct WatchHistoryItem: Codable, Identifiable, Hashable {
    let video: CmsVideo
    let episode: CmsEpisode
    let watchedAt: Date
    var id: String { episode.url }
}

/// 观看统计（对应 `ProfileScreenKt`：观看活动、最近7天、本月观看、刷剧 TOP3、类型分布）。
struct WatchStats {
    let totalCount: Int
    let todayCount: Int
    let weekCount: Int
    let monthCount: Int
    let movieCount: Int
    let seriesCount: Int
    /// 刷剧 TOP3（按影片名聚合，取观看次数最多的前三）。
    let topShows: [(name: String, count: Int)]
    /// 类型分布（按 typeName 聚合）。
    let genreDistribution: [(name: String, count: Int)]

    static let empty = WatchStats(totalCount: 0, todayCount: 0, weekCount: 0, monthCount: 0, movieCount: 0, seriesCount: 0, topShows: [], genreDistribution: [])

    /// 从观看历史计算统计。
    static func compute(from history: [WatchHistoryItem], now: Date = Date(), calendar: Calendar = .current) -> WatchStats {
        guard !history.isEmpty else { return .empty }
        let startOfDay = calendar.startOfDay(for: now)
        let startOfWeek = calendar.date(byAdding: .day, value: -6, to: startOfDay) ?? startOfDay
        let startOfMonth = calendar.dateInterval(of: .month, for: now)?.start ?? startOfDay

        var today = 0, week = 0, month = 0, movies = 0, series = 0
        var showCounts: [String: Int] = [:]
        var genreCounts: [String: Int] = [:]
        for item in history {
            let d = item.watchedAt
            if d >= startOfDay { today += 1 }
            if d >= startOfWeek { week += 1 }
            if d >= startOfMonth { month += 1 }
            if item.video.typeName.contains("剧") || item.video.typeName.contains("连续") || item.video.episodes.first?.count ?? 0 > 1 {
                series += 1
            } else {
                movies += 1
            }
            showCounts[item.video.name, default: 0] += 1
            if !item.video.typeName.isEmpty {
                genreCounts[item.video.typeName, default: 0] += 1
            }
        }
        let top = showCounts.sorted { $0.value > $1.value }.prefix(3).map { (name: $0.key, count: $0.value) }
        let genres = genreCounts.sorted { $0.value > $1.value }.map { (name: $0.key, count: $0.value) }
        return WatchStats(
            totalCount: history.count, todayCount: today, weekCount: week, monthCount: month,
            movieCount: movies, seriesCount: series, topShows: Array(top), genreDistribution: Array(genres)
        )
    }

    /// 最近 7 天每日观看次数（按日期升序），对应「最近7天」柱状图。
    static func last7Days(from history: [WatchHistoryItem], now: Date = Date(), calendar: Calendar = .current) -> [(day: String, count: Int)] {
        let startOfDay = calendar.startOfDay(for: now)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "E"
        var out: [(day: String, count: Int)] = []
        for offset in stride(from: -6, through: 0, by: 1) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: startOfDay) else { continue }
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            let count = history.filter { $0.watchedAt >= day && $0.watchedAt < next }.count
            out.append((day: formatter.string(from: day), count: count))
        }
        return out
    }
}
