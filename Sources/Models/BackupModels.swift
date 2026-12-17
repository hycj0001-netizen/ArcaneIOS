import Foundation

/// 订阅配置（对应 FongMi Config：url + name），放在 Models 层便于备份编解码与测试。
struct Subscription: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var url: String
}

/// 备份数据（对应 `LibraryScreensKt` 的「备份与恢复内容」）。
struct ArcaneBackup: Codable {
    var version: Int = 1
    var createdAt: Date = Date()
    var subscriptions: [Subscription] = []
    var history: [WatchHistoryItem] = []
    var favorites: [CmsVideo] = []
    var disabledSiteKeys: [String] = []
    var pinnedSearchSites: [String] = []
    var searchHistory: [SearchHistoryEntry] = []

    /// 导出为格式化 JSON 字符串。
    func exportJSON() -> String? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 从 JSON 解析备份。
    static func importJSON(_ text: String) -> ArcaneBackup? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = text.data(using: .utf8) else { return nil }
        return try? dec.decode(ArcaneBackup.self, from: data)
    }
}
