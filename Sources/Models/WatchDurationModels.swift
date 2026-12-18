import Foundation

/// 单部影片的累计观看时长（对应 `ProfileScreenKt` 的「观看时长 / %.2f 小时」）。
struct WatchDurationRecord: Codable, Hashable {
    let siteKey: String
    let videoId: String
    let name: String
    var seconds: Double

    var key: String { siteKey + "|" + videoId }
}

/// 观看时长纯逻辑（不依赖网络/存储，可单测）。
enum WatchDurationTools {
    /// 累加一次观看秒数，返回更新后的记录表。
    static func adding(seconds: Double, video: CmsVideo, to records: [String: WatchDurationRecord]) -> [String: WatchDurationRecord] {
        guard seconds > 0 else { return records }
        var copy = records
        let key = video.siteKey + "|" + video.id
        if var existing = copy[key] {
            existing.seconds += seconds
            copy[key] = existing
        } else {
            copy[key] = WatchDurationRecord(siteKey: video.siteKey, videoId: video.id, name: video.name, seconds: seconds)
        }
        return copy
    }

    /// 总观看秒数。
    static func totalSeconds(_ records: [String: WatchDurationRecord]) -> Double {
        records.values.reduce(0) { $0 + $1.seconds }
    }

    /// 观看时长排行（按秒数降序）。
    static func topShows(_ records: [String: WatchDurationRecord], limit: Int = 3) -> [WatchDurationRecord] {
        records.values.sorted { $0.seconds > $1.seconds }.prefix(limit).map { $0 }
    }

    /// 时长可读化：不足 1 分钟显示秒，不足 1 小时显示分钟，否则显示小时（保留 2 位小数）。
    static func formatHours(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0 分钟" }
        if seconds < 60 { return "\(Int(seconds)) 秒" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟" }
        return String(format: "%.2f 小时", seconds / 3600)
    }
}

/// 观看时长持久化（UserDefaults JSON）。
enum WatchDurationStore {
    static let key = "arcane.watchDurations.v1"

    static func load() -> [String: WatchDurationRecord] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([String: WatchDurationRecord].self, from: data) else { return [:] }
        return saved
    }

    static func save(_ records: [String: WatchDurationRecord]) {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
