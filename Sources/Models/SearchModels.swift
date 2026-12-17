import Foundation

/// 搜索历史（对应 `BrowseScreensKt` 的「搜索历史」与 `ExactSearch`）。
struct SearchHistoryEntry: Codable, Hashable, Identifiable {
    let keyword: String
    let date: Date
    var id: String { keyword }
}

/// 搜索历史持久化（UserDefaults JSON）。
enum SearchHistoryStore {
    static let key = "arcane.searchHistory.v1"
    static let maxCount = 30

    static func load() -> [SearchHistoryEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([SearchHistoryEntry].self, from: data) else { return [] }
        return saved
    }

    static func save(_ entries: [SearchHistoryEntry]) {
        if let data = try? JSONEncoder().encode(Array(entries.prefix(maxCount))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// 搜索请求解析结果。
struct SearchQuery: Equatable {
    /// 原始输入。
    let raw: String
    /// 去掉站源前缀（如 `@源名`）后的关键词。
    let keyword: String
    /// 指定站源名（`@源名 关键词` 形式），nil 表示全部可搜索站源。
    let siteName: String?
    /// 精确搜索（`ExactSearch`：整词匹配，不拆词）。
    let exact: Bool

    /// 解析规则：
    /// - `@源名 关键词`：只搜该站源
    /// - `!关键词`：精确搜索
    /// - 其余：普通聚合搜索
    static func parse(_ input: String) -> SearchQuery {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var siteName: String?
        var exact = false
        if s.hasPrefix("!") {
            exact = true
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        if s.hasPrefix("@"), let space = s.firstIndex(where: { $0 == " " || $0 == "\t" }) {
            let name = String(s[s.index(after: s.startIndex)..<space]).trimmingCharacters(in: .whitespaces)
            let rest = String(s[space...]).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty && !rest.isEmpty {
                siteName = name
                s = rest
            }
        }
        if s.hasPrefix("!") {
            exact = true
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return SearchQuery(raw: input, keyword: s, siteName: siteName, exact: exact)
    }
}

/// 搜索结果按站源分组。
struct SearchGroupResult: Identifiable {
    let site: TVBoxSite
    let videos: [CmsVideo]
    var id: String { site.key }
}
