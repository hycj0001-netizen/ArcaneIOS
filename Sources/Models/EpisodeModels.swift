import Foundation

/// 选集排序（对应 `DetailEpisodesKt` 的「切换为正序/倒序」）。
enum EpisodeOrder: String, CaseIterable, Codable {
    case ascending
    case descending

    var title: String { self == .ascending ? "正序" : "倒序" }
}

/// 集名处理（对应 `DetailEpisodesKt` 的「显示精简集名」与 `EpisodeList`）。
enum EpisodeNameTools {
    /// 精简集名：去掉常见前缀/后缀装饰，保留「第 N 集」「EP01」等核心。
    static func simplified(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 去掉方括号/圆括号里的补充信息（如 [HD]、【完结】）
        for pattern in ["\\[[^\\]]*\\]", "【[^】]*】", "（[^）]*）", "\\([^)]*\\)"] {
            s = s.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        // 多个连续空白压成一个
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? raw : s
    }

    /// 从集名中解析集号（1-based），用于「跳转到指定集数」。解析失败返回 nil。
    static func number(from raw: String) -> Int? {
        let patterns = ["第\\s*(\\d+)\\s*[集话話期]", "(?i)\\bEP?\\s*(\\d+)\\b", "(?i)S\\d+E(\\d+)", "^\\s*(\\d+)\\s*$", "\\b(\\d{1,4})\\b"]
        for p in patterns {
            if let re = try? NSRegularExpression(pattern: p),
               let m = re.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
               m.numberOfRanges > 1,
               let r = Range(m.range(at: 1), in: raw),
               let n = Int(raw[r]) {
                return n
            }
        }
        return nil
    }

    /// 在剧集列表中查找指定集号对应的下标（找不到则返回 nil）。
    static func index(ofEpisode number: Int, in episodes: [CmsEpisode]) -> Int? {
        episodes.firstIndex { self.number(from: $0.name) == number }
    }

    /// 按顺序重排剧集。
    static func ordered(_ episodes: [CmsEpisode], order: EpisodeOrder) -> [CmsEpisode] {
        order == .ascending ? episodes : episodes.reversed()
    }
}

/// 选集中的剧集在按集号跳转时的范围限制。
enum EpisodeRange {
    static func clamp(_ number: Int, in episodes: [CmsEpisode]) -> Int? {
        guard !episodes.isEmpty else { return nil }
        return min(max(number, 1), episodes.count)
    }
}
