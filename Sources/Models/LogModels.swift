import Foundation

/// 运行日志条目（对应 `LibraryScreensKt` 的「运行日志 / 导出日志 / 复制日志 / 清空日志」）。
struct LogEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let date: Date
    let level: String
    let message: String

    init(id: UUID = UUID(), date: Date = Date(), level: String, message: String) {
        self.id = id
        self.date = date
        self.level = level
        self.message = message
    }
}

/// 日志纯逻辑（不依赖存储，可单测）。
enum LogTools {
    /// 追加一条日志到最前面，并按上限截断（保留最新）。
    static func adding(_ entry: LogEntry, to entries: [LogEntry], limit: Int = 500) -> [LogEntry] {
        var copy = [entry]
        copy.append(contentsOf: entries)
        return trim(copy, limit: limit)
    }

    /// 截断到上限条数。
    static func trim(_ entries: [LogEntry], limit: Int = 500) -> [LogEntry] {
        guard limit > 0, entries.count > limit else { return entries }
        return Array(entries.prefix(limit))
    }

    /// 导出为纯文本（每行：时间 [级别] 内容）。
    static func exportText(_ entries: [LogEntry]) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return entries.map { "\(f.string(from: $0.date)) [\($0.level)] \($0.message)" }.joined(separator: "\n")
    }
}

/// 日志持久化（UserDefaults JSON）。
enum LogStore {
    static let key = "arcane.logs.v1"

    static func load() -> [LogEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([LogEntry].self, from: data) else { return [] }
        return saved
    }

    static func save(_ entries: [LogEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
