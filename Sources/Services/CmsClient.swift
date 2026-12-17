import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// TVBox / FongMi 的 HTTP 采集源网络客户端（ac=list / ac=videolist），解析细节在 `CmsParser`。
enum CmsClient {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    // MARK: - URL 与请求

    static func endpoint(_ api: String, params: [String: String]) -> URL? {
        guard var comps = URLComponents(string: api) else { return nil }
        var items = (comps.queryItems ?? []).filter { item in !params.keys.contains(item.name) }
        for (k, v) in params { items.append(URLQueryItem(name: k, value: v)) }
        comps.queryItems = items
        return comps.url
    }

    private static func request(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        // 站点级自定义请求头覆盖默认值（如 Referer / Cookie / 专用 UA）
        for (key, value) in headers {
            req.setValue(value, forHTTPHeaderField: key)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw CmsError.http(http.statusCode)
        }
        if data.isEmpty { throw CmsError.empty }
        return data
    }

    // MARK: - 分类

    static func categories(site: TVBoxSite) async throws -> [CmsCategory] {
        guard let url = endpoint(site.api, params: ["ac": "list"]) else { throw CmsError.badEndpoint }
        let data = try await request(url, headers: site.headers)
        if CmsParser.looksLikeXML(data) {
            let p = CmsXMLParser(siteKey: site.key)
            try p.parse(data)
            return p.categories
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw CmsError.badResponse
        }
        let arr = obj["class"] as? [Any] ?? []
        var out: [CmsCategory] = []
        for it in arr {
            guard let d = it as? [String: Any] else { continue }
            let id = CmsParser.str(d["type_id"])
            let name = CmsParser.str(d["type_name"])
            if id.isEmpty && name.isEmpty { continue }
            out.append(CmsCategory(id: id.isEmpty ? name : id, name: name.isEmpty ? id : name, parentId: CmsParser.str(d["type_pid"])))
        }
        return out
    }

    // MARK: - 列表 / 搜索

    static func videos(site: TVBoxSite, categoryId: String?, page: Int, keyword: String? = nil) async throws -> [CmsVideo] {
        var params: [String: String] = ["ac": "videolist", "pg": String(page)]
        if let c = categoryId, !c.isEmpty { params["t"] = c }
        if let k = keyword, !k.isEmpty {
            params["wd"] = k
            params.removeValue(forKey: "pg")
        }
        guard let url = endpoint(site.api, params: params) else { throw CmsError.badEndpoint }
        let data = try await request(url, headers: site.headers)
        if CmsParser.looksLikeXML(data) {
            let p = CmsXMLParser(siteKey: site.key)
            try p.parse(data)
            return p.videos
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw CmsError.badResponse
        }
        let arr = obj["list"] as? [Any] ?? []
        var out: [CmsVideo] = []
        for item in arr {
            if let d = item as? [String: Any] {
                let v = CmsParser.video(from: d, siteKey: site.key)
                if !v.name.isEmpty { out.append(v) }
            }
        }
        return out
    }

    static func search(site: TVBoxSite, keyword: String) async throws -> [CmsVideo] {
        try await videos(site: site, categoryId: nil, page: 1, keyword: keyword)
    }

    // MARK: - 详情

    static func detail(site: TVBoxSite, id: String) async throws -> CmsVideo {
        guard let url = endpoint(site.api, params: ["ac": "videolist", "ids": id]) else { throw CmsError.badEndpoint }
        let data = try await request(url, headers: site.headers)
        if CmsParser.looksLikeXML(data) {
            let p = CmsXMLParser(siteKey: site.key)
            try p.parse(data)
            guard let first = p.videos.first else { throw CmsError.empty }
            return first
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw CmsError.badResponse
        }
        if let arr = obj["list"] as? [Any], let first = arr.first as? [String: Any] {
            let v = CmsParser.video(from: first, siteKey: site.key)
            if v.id.isEmpty && v.name.isEmpty { throw CmsError.empty }
            return v
        }
        if let d = obj["data"] as? [String: Any], let list = d["list"] as? [Any], let first = list.first as? [String: Any] {
            return CmsParser.video(from: first, siteKey: site.key)
        }
        throw CmsError.empty
    }

    static func friendly(_ error: Error) -> String {
        if let e = error as? CmsError { return e.errorDescription ?? "请求失败" }
        if let e = error as? SubscriptionLoader.LoadError { return e.errorDescription ?? "请求失败" }
        if let e = error as? TVBoxConfigParser.ParseError { return e.errorDescription ?? "解析失败" }
        let ns = error as NSError
        switch ns.code {
        case NSURLErrorTimedOut: return "请求超时（源站响应慢或线路不通）"
        case NSURLErrorNotConnectedToInternet: return "网络不可用"
        case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed: return "域名解析或连接失败（源站可能已失效）"
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted: return "HTTPS 证书校验失败"
        case NSURLErrorAppTransportSecurityRequiresSecureConnection: return "被 ATS 拦截了明文 HTTP 请求"
        case NSURLErrorCancelled: return "请求已取消"
        default: return ns.localizedDescription
        }
    }
}
