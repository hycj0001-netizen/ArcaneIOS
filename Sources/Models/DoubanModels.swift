import Foundation

/// 豆瓣热榜条目（对应 `DoubanHot`）。
struct DoubanItem: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let rating: String
    let cover: String
    let url: String
    let rank: Int
}

/// 豆瓣热榜解析（对应 `DoubanHot`）：纯逻辑解析热榜 HTML/JSON 中的条目。
enum DoubanTools {
    /// 从豆瓣榜单页 HTML 中解析条目（`<a href=...><img ...></a>` + 评分）。
    static func parseHotHTML(_ html: String) -> [DoubanItem] {
        var out: [DoubanItem] = []
        // 常见结构：<li ...><a href="https://movie.douban.com/subject/ID/" ...><img src="封面" alt="片名"></a> ... <span class="rating_num">评分</span>
        guard let liRe = try? NSRegularExpression(pattern: "<li[^>]*>([\\s\\S]*?)</li>", options: .caseInsensitive) else { return [] }
        let ns = html as NSString
        var rank = 0
        for m in liRe.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let block = ns.substring(with: m.range(at: 1))
            guard let href = firstCapture(block, pattern: "href=\"([^\"]*movie\\.douban\\.com/subject/[^\"]+)\""),
                  let title = firstCapture(block, pattern: "alt=\"([^\"]+)\""),
                  let cover = firstCapture(block, pattern: "src=\"([^\"]+)\"") else { continue }
            let rating = firstCapture(block, pattern: "rating_num[^>]*>([^<]+)<") ?? ""
            let id = href.components(separatedBy: "/subject/").last?.components(separatedBy: "/").first ?? href
            rank += 1
            out.append(DoubanItem(id: id, title: title, rating: rating, cover: cover, url: href, rank: rank))
        }
        return out
    }

    /// 星级评分归一化：`9.2` → 0.92（用于进度条/星级展示）。
    static func ratingFraction(_ rating: String) -> Double {
        guard let v = Double(rating.trimmingCharacters(in: .whitespaces)) else { return 0 }
        if v <= 10 { return min(1, v / 10) }
        return min(1, v / 100)
    }

    private static func firstCapture(_ text: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > 1,
              let range = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
