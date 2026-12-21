import Foundation

/// 直播批量管理（对应 `LiveBatch`）：批量导入/去重/校验直播订阅。
enum LiveBatchTools {
    /// 从多行文本批量解析直播源（每行：`名称,地址` 或纯地址）。
    static func parseLines(_ text: String) -> [LiveSubscription] {
        var out: [LiveSubscription] = []
        for line in text.components(separatedBy: .newlines) {
            let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty { continue }
            let parts = s.components(separatedBy: ",")
            let name: String
            let url: String
            if parts.count >= 2, parts.last?.hasPrefix("http") == true {
                name = parts.dropLast().joined(separator: ",").trimmingCharacters(in: .whitespaces)
                url = parts.last!.trimmingCharacters(in: .whitespaces)
            } else {
                name = (URL(string: s)?.host ?? "直播源")
                url = s
            }
            guard LiveSubscriptionStore.validate(url: url) else { continue }
            out.append(LiveSubscription(name: name.isEmpty ? "直播源" : name, url: url))
        }
        return dedupe(out)
    }

    /// 按 URL 去重（保留首个）。
    static func dedupe(_ list: [LiveSubscription]) -> [LiveSubscription] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.url).inserted }
    }

    /// 合并到现有列表（按 URL 去重，新-added 在前）。
    static func merge(_ new: [LiveSubscription], into existing: [LiveSubscription]) -> [LiveSubscription] {
        let existingURLs = Set(existing.map { $0.url })
        let added = new.filter { !existingURLs.contains($0.url) }
        return added + existing
    }
}
