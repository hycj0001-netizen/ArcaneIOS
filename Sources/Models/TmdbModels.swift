import Foundation

/// TMDB 搜索结果条目（对应 `TmdbCover` 的 TMDB 匹配）。
struct TmdbResult: Identifiable, Hashable, Codable {
    let id: Int
    let title: String
    let releaseDate: String
    let posterPath: String
    let overview: String
    let voteAverage: Double

    var year: String { String(releaseDate.prefix(4)) }
}

/// TMDB 配置（对应 `TmdbCover` 的 `arcane_tmdb_cover` / TMDB 设置）。
struct TmdbConfig: Codable {
    var apiKey: String = ""
    /// 图片基础地址（默认 TMDB 官方），可换成反代地址。
    var imageBase: String = "https://image.tmdb.org/t/p/"
    /// 封面尺寸：w342 / w500 / original。
    var posterSize: String = "w500"

    static let defaultImageBase = "https://image.tmdb.org/t/p/"
    static let posterSizes = ["w185", "w342", "w500", "w780", "original"]
}

/// TMDB 纯逻辑（不依赖网络，可单测）：配置校验、图片 URL 构造、标题匹配评分。
enum TmdbTools {
    /// 配置是否有效（有 apiKey）。
    static func isValid(_ config: TmdbConfig) -> Bool {
        !config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 构造 TMDB 海报 URL：`imageBase + size + path`（path 形如 /xxx.jpg）。
    static func posterURL(path: String, config: TmdbConfig) -> URL? {
        guard !path.isEmpty else { return nil }
        var base = config.imageBase.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = TmdbConfig.defaultImageBase }
        if !base.hasSuffix("/") { base += "/" }
        let p = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let size = config.posterSize.isEmpty ? "w500" : config.posterSize
        let raw = base + size + "/" + p
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// 标题匹配评分（用于把影片名匹配到 TMDB 条目）：完全相等 100，包含 80，去符号后相等 90，否则 0。
    static func matchScore(query: String, candidate: String) -> Int {
        let norm: (String) -> String = { s in
            let lower = s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            return lower.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        }
        let a = norm(query)
        let b = norm(candidate)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b { return 100 }
        if a.contains(b) || b.contains(a) { return 80 }
        return 0
    }

    /// 从候选里选最佳匹配（评分最高，同分取第一个）。
    static func bestMatch<T>(query: String, candidates: [(item: T, title: String)]) -> T? {
        var best: (item: T, score: Int)?
        for c in candidates {
            let s = matchScore(query: query, candidate: c.title)
            if s > (best?.score ?? 0) {
                best = (c.item, s)
            }
        }
        return best?.item
    }

    /// 年份是否匹配（TMDB 条目年份与影片年份一致或相差 1 年内）。
    static func yearMatches(_ a: String, _ b: String) -> Bool {
        guard let ya = Int(a), let yb = Int(b) else { return false }
        return abs(ya - yb) <= 1
    }

    /// 解析 TMDB API 结果条目（电影/电视剧字段回退），纯逻辑可单测。
    static func parseResult(_ raw: Any?) -> TmdbResult? {
        guard let d = raw as? [String: Any] else { return nil }
        let id = (d["id"] as? NSNumber)?.intValue ?? 0
        let title = (d["title"] as? String) ?? (d["name"] as? String) ?? ""
        guard id > 0, !title.isEmpty else { return nil }
        return TmdbResult(
            id: id, title: title,
            releaseDate: (d["release_date"] as? String) ?? (d["first_air_date"] as? String) ?? "",
            posterPath: (d["poster_path"] as? String) ?? "",
            overview: (d["overview"] as? String) ?? "",
            voteAverage: (d["vote_average"] as? NSNumber)?.doubleValue ?? 0
        )
    }
}

/// TMDB 配置持久化（UserDefaults JSON）。
enum TmdbStore {
    static let key = "arcane.tmdb.config.v1"

    static func load() -> TmdbConfig {
        guard let data = UserDefaults.standard.data(forKey: key),
              let cfg = try? JSONDecoder().decode(TmdbConfig.self, from: data) else { return TmdbConfig() }
        return cfg
    }

    static func save(_ config: TmdbConfig) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
