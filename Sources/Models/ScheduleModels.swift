import Foundation

/// 分集排期条目（对应 `WatchLibraryScreensKt` 的「播出日历 / 分集排期」）。
struct EpisodeSchedule: Identifiable, Hashable, Codable {
    let id = UUID()
    let showName: String
    let episode: Int
    let airDate: Date
    let title: String

    init(showName: String, episode: Int, airDate: Date, title: String = "") {
        self.showName = showName
        self.episode = episode
        self.airDate = airDate
        self.title = title
    }
}

/// 播出日历纯逻辑（可单测）。
enum ScheduleTools {
    /// 从备注推断每周更新日（如「每周五更新」「周五更新」→ 5；周日=7）。
    static func weekday(from remark: String) -> Int? {
        let map: [String: Int] = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "日": 7, "天": 7]
        for (key, value) in map {
            if remark.contains("周\(key)") || remark.contains("星期\(key)") || remark.contains("每\(key)") { return value }
        }
        if remark.lowercased().contains("mon") { return 1 }
        if remark.lowercased().contains("fri") { return 5 }
        return nil
    }

    /// 根据追剧条目与更新日生成未来 N 天的排期（简化：每周同一天播出一集）。
    static func generate(for shows: [TrackedShow], from date: Date = Date(), days: Int = 14, calendar: Calendar = .current) -> [EpisodeSchedule] {
        var out: [EpisodeSchedule] = []
        let start = calendar.startOfDay(for: date)
        for show in shows {
            guard let weekday = weekday(from: show.video.remark) else { continue }
            var episode = show.latestEpisodeCount + 1
            for offset in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
                let comps = calendar.dateComponents([.weekday], from: day)
                if comps.weekday == weekday {
                    out.append(EpisodeSchedule(showName: show.video.name, episode: episode, airDate: day))
                    episode += 1
                }
            }
        }
        return out.sorted { $0.airDate < $1.airDate }
    }

    /// 按日期分组排期。
    static func groupByDay(_ schedules: [EpisodeSchedule], calendar: Calendar = .current) -> [(day: Date, items: [EpisodeSchedule])] {
        var buckets: [Date: [EpisodeSchedule]] = [:]
        for s in schedules {
            let day = calendar.startOfDay(for: s.airDate)
            buckets[day, default: []].append(s)
        }
        return buckets.keys.sorted().map { ($0, buckets[$0] ?? []) }
    }

    /// 排期标题（第 N 集 / 自定义标题）。
    static func title(_ s: EpisodeSchedule) -> String {
        s.title.isEmpty ? "第 \(s.episode) 集" : s.title
    }
}
