import Foundation

/// TMDB 在线客户端：搜索影片 + 详情 + 封面 URL（Bearer Token / api_key）。
final class TmdbClient {
    private let config: TmdbConfig

    init(config: TmdbConfig = TmdbStore.load()) {
        self.config = config
    }

    var isConfigured: Bool { TmdbTools.isValid(config) }

    /// 搜索影片：`/search/movie?query=...&year=...`。
    func search(query: String, year: String? = nil, page: Int = 1) async throws -> [TmdbResult] {
        guard isConfigured else { return [] }
        var comps = URLComponents(string: "https://api.themoviedb.org/3/search/movie")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "language", value: "zh-CN")
        ]
        if let y = year, !y.isEmpty { items.append(URLQueryItem(name: "year", value: y)) }
        comps?.queryItems = items
        guard let url = comps?.url else { return [] }
        let data = try await request(url)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let arr = obj?["results"] as? [Any] ?? []
        return arr.compactMap { TmdbTools.parseResult($0) }
    }

    /// 影片详情（取封面/简介）：
    func detail(id: Int) async throws -> TmdbResult? {
        guard isConfigured, let url = URL(string: "https://api.themoviedb.org/3/movie/\(id)?language=zh-CN") else { return nil }
        let data = try await request(url)
        return TmdbTools.parseResult(try? JSONSerialization.jsonObject(with: data))
    }

    /// 封面 URL（用配置的图片基础地址与尺寸）。
    func posterURL(path: String) -> URL? {
        TmdbTools.posterURL(path: path, config: config)
    }

    /// 拉取海报池（`/movie/{id}/images` 或 `/tv/{id}/images`）：无字优先、补有字去重、最多 20 张。
    func posterPool(id: Int, mediaType: String = "movie") async throws -> [String] {
        guard isConfigured else { return [] }
        let type = mediaType == "tv" ? "tv" : "movie"
        guard let url = URL(string: "https://api.themoviedb.org/3/\(type)/\(id)/images?include_image_language=zh,en,null") else { return [] }
        let data = try await request(url)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return PosterPool.build(from: PosterPool.parsePosters(obj))
    }

    private func request(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        // 支持 v4 Bearer Token 与 v3 api_key
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.hasPrefix("eyJ") || key.count > 40 {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        } else if var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            var items = comps.queryItems ?? []
            items.append(URLQueryItem(name: "api_key", value: key))
            comps.queryItems = items
            if let u = comps.url { req.url = u }
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "TmdbClient", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "TMDB 返回 HTTP \(http.statusCode)"])
        }
        return data
    }
}
