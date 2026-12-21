import Foundation

/// 详情页海报展示方式（对应 TMDB 设置的海报展示：固定 / 随机 / 轮播）。
enum PosterDisplayMode: String, CaseIterable, Identifiable {
    case fixed = "fixed"
    case random = "random"
    case carousel = "carousel"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fixed: return "固定"
        case .random: return "随机"
        case .carousel: return "轮播"
        }
    }

    static func from(_ raw: String) -> PosterDisplayMode {
        PosterDisplayMode(rawValue: raw) ?? .fixed
    }
}

/// TMDB `images.posters` 条目。
struct TmdbPoster: Hashable {
    let filePath: String
    let language: String?
    let voteAverage: Double

    /// 无字海报（`iso_639_1` 为 null 或空串）。
    var isTextless: Bool {
        (language ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// 海报池纯逻辑（无字优先、补有字去重，最多 20 张）。
enum PosterPool {
    static let maxCount = 20
    static let carouselInterval: Double = 8

    /// 解析 `images.posters` 数组，或整个详情/图片接口响应（取 `images.posters` / `posters`）。
    static func parsePosters(_ raw: Any?) -> [TmdbPoster] {
        var array: [Any] = []
        if let arr = raw as? [Any] {
            array = arr
        } else if let dict = raw as? [String: Any] {
            if let images = dict["images"] as? [String: Any], let arr = images["posters"] as? [Any] {
                array = arr
            } else if let arr = dict["posters"] as? [Any] {
                array = arr
            }
        }
        var out: [TmdbPoster] = []
        for item in array {
            guard let d = item as? [String: Any], let path = d["file_path"] as? String, !path.isEmpty else { continue }
            let language = d["iso_639_1"] as? String
            let vote = (d["vote_average"] as? NSNumber)?.doubleValue ?? 0
            out.append(TmdbPoster(filePath: path, language: language, voteAverage: vote))
        }
        return out
    }

    /// 组池：无字海报排前、有字海报补后，各自按评分降序（同分保持输入顺序），按 file_path 去重，最多 `max` 张。
    static func build(from posters: [TmdbPoster], max: Int = PosterPool.maxCount) -> [String] {
        guard max > 0 else { return [] }
        let indexed = posters.enumerated().filter { !$0.element.filePath.isEmpty }
        let ordered: (TmdbPoster, TmdbPoster) -> Bool = { a, b in
            a.voteAverage == b.voteAverage ? false : a.voteAverage > b.voteAverage
        }
        let sorted = indexed.sorted { a, b in
            if a.element.isTextless != b.element.isTextless { return a.element.isTextless }
            if a.element.voteAverage != b.element.voteAverage { return ordered(a.element, b.element) }
            return a.offset < b.offset
        }
        var seen = Set<String>()
        var out: [String] = []
        for item in sorted {
            let path = item.element.filePath
            if seen.insert(path).inserted {
                out.append(path)
                if out.count >= max { break }
            }
        }
        return out
    }
}

/// 池子取图规则（固定 / 随机 / 轮播）。
enum PosterPoolPicker {
    /// 进入详情或切换模式时的初始索引。
    /// 固定 = 第一张（或指定固定索引，越界钳制）；随机 = 随机一张（越界钳制）；轮播 = 第一张。
    static func initialIndex(mode: PosterDisplayMode, poolCount: Int, fixedIndex: Int = 0, random: () -> Int) -> Int {
        guard poolCount > 0 else { return 0 }
        switch mode {
        case .fixed:
            return min(max(fixedIndex, 0), poolCount - 1)
        case .random:
            return min(max(random(), 0), poolCount - 1)
        case .carousel:
            return 0
        }
    }

    /// 轮播下一张（到末尾回到第一张）；非轮播模式保持当前索引（钳制在池内）。
    static func nextIndex(mode: PosterDisplayMode, currentIndex: Int, poolCount: Int) -> Int {
        guard poolCount > 0 else { return 0 }
        let clamped = min(max(currentIndex, 0), poolCount - 1)
        guard mode == .carousel else { return clamped }
        return (clamped + 1) % poolCount
    }
}

/// 海报轮播单链计时守卫：
/// - 代次令牌：每次重建计时链 `restart()` 后旧令牌立即失效，旧回调不会翻页；
/// - 最小翻页间隔守卫（8 秒）：同一令牌被重复触发（例如动画步进误回调）也不会在 8 秒内翻第二次。
struct PosterCarouselGuard {
    static let interval: Double = PosterPool.carouselInterval
    private(set) var generation: Int = 0
    private(set) var lastFlip: Double?

    /// 重建计时链：代次 +1，清空上次翻页时间，返回新令牌。
    @discardableResult
    mutating func restart() -> Int {
        generation += 1
        lastFlip = nil
        return generation
    }

    /// 计时回调尝试翻页：令牌过期或距上次翻页不足 8 秒都返回 false。
    mutating func consumeFlip(token: Int, now: Double) -> Bool {
        guard token == generation else { return false }
        if let last = lastFlip, now - last < Self.interval { return false }
        lastFlip = now
        return true
    }
}

/// 每个视频缓存的海报池。
struct SavedPosterPool: Codable, Equatable {
    var tmdbId: Int?
    var paths: [String]
}

/// 海报池与展示方式持久化。
enum PosterPoolStore {
    /// 详情页海报展示方式（fixed / random / carousel，默认 fixed）。
    static let modeKey = "arcane.mod.tmdb_poster_mode"
    static let cacheKeyPrefix = "arcane.posterPool.v1."
    static let indexKey = "arcane.posterPool.v1.index"
    static let maxCachedVideos = 300

    static var defaultMode: PosterDisplayMode { .fixed }

    static func cacheKey(siteKey: String, videoId: String) -> String {
        cacheKeyPrefix + siteKey + "." + videoId
    }

    static func load(siteKey: String, videoId: String) -> SavedPosterPool? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(siteKey: siteKey, videoId: videoId)),
              let saved = try? JSONDecoder().decode(SavedPosterPool.self, from: data),
              !saved.paths.isEmpty else { return nil }
        return saved
    }

    static func save(_ saved: SavedPosterPool, siteKey: String, videoId: String) {
        guard !saved.paths.isEmpty, let data = try? JSONEncoder().encode(saved) else { return }
        let key = cacheKey(siteKey: siteKey, videoId: videoId)
        let defaults = UserDefaults.standard
        defaults.set(data, forKey: key)
        var keys = defaults.stringArray(forKey: indexKey) ?? []
        keys.removeAll { $0 == key }
        keys.append(key)
        while keys.count > maxCachedVideos {
            let oldest = keys.removeFirst()
            defaults.removeObject(forKey: oldest)
        }
        defaults.set(keys, forKey: indexKey)
    }

    static func clear() {
        let defaults = UserDefaults.standard
        for key in defaults.stringArray(forKey: indexKey) ?? [] {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: indexKey)
    }
}
