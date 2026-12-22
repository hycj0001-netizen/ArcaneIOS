import Foundation

enum PythonSourceError: LocalizedError {
    case noSource
    case badURL
    case http(Int)
    case badArgs

    var errorDescription: String? {
        switch self {
        case .noSource:
            return "没有找到该站点的 Python 源文件：请到「我的 → Python 源导入」导入同名 .py（例如 csp_DoubanSearch.py），或使用 api 为 http(s)://…py 的源"
        case .badURL: return "Python 源的 api 不是有效的 http/https 地址"
        case .http(let code): return "下载 Python 源返回 HTTP \(code)"
        case .badArgs: return "Python 源调用参数无法序列化"
        }
    }
}

/// 下载的远程 Python 源缓存（Application Support/ArcanePythonSourceCache/）。
enum PythonSourceCache {
    static func directoryURL() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent("ArcanePythonSourceCache", isDirectory: true)
    }
}

/// Python 爬虫源客户端：把 .py 源（api 以 .py 结尾，或 csp_ 站点匹配到本地导入的同名 .py）
/// 交给嵌入式 CPython 3.13 执行。
///
/// 底层复用 BieCuiLe iOS 的 runner.py 契约（与本工程 `JSBridge` 的短名 method 一致）：
/// `call(key, path, ext, method, argsJSON) → JSON 字符串`
/// - home → `homeContent(filter)`；category → `categoryContent(tid, pg, filter, extend)`
/// - detail → `detailContent([id])`；search → `searchContent(wd, quick, pg)`
/// - player → `playerContent(flag, id, vipFlags)`
final class PythonSpiderClient {
    let site: TVBoxSite
    private let ext: String

    init(site: TVBoxSite) {
        self.site = site
        self.ext = site.ext
    }

    /// 已导入/已缓存的本地 .py 源文件路径（文件名与站点 api 对应）。
    static func localSourcePath(for site: TVBoxSite) -> String? {
        let names = PythonSourceTools.candidateFileNames(forAPI: site.api)
        guard !names.isEmpty else { return nil }
        let fm = FileManager.default
        var dirs: [URL] = []
        if let imported = PythonSourceStore.directoryURL() { dirs.append(imported) }
        if let cached = PythonSourceCache.directoryURL() { dirs.append(cached) }
        for dir in dirs {
            for name in names {
                let url = dir.appendingPathComponent(name)
                if fm.fileExists(atPath: url.path) { return url.path }
            }
        }
        return nil
    }

    /// 该站点是否走 Python 运行时：api 是 .py 地址，或是 csp_ 站点且本地有同名 .py 导入源。
    static func requiresPython(_ site: TVBoxSite) -> Bool {
        if site.isPythonSource { return true }
        if site.isSpider && localSourcePath(for: site) != nil { return true }
        return false
    }

    private func resolvedPath() async throws -> String {
        if let local = Self.localSourcePath(for: site) { return local }
        guard site.isPythonSource else { throw PythonSourceError.noSource }
        let raw = site.apiBaseWithoutQuery
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw PythonSourceError.badURL
        }
        guard let dir = PythonSourceCache.directoryURL(), let name = PythonSourceTools.localFileName(forAPI: raw) else {
            throw PythonSourceError.noSource
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: dest.path) {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw PythonSourceError.http(http.statusCode)
            }
            guard !data.isEmpty else { throw PythonSourceError.noSource }
            try data.write(to: dest, options: .atomic)
        }
        return dest.path
    }

    private func call(_ method: String, args: [Any]) async throws -> String {
        let path = try await resolvedPath()
        guard let argsData = try? JSONSerialization.data(withJSONObject: args), let argsJSON = String(data: argsData, encoding: .utf8) else {
            throw PythonSourceError.badArgs
        }
        return try await PythonRuntime.shared.call(key: site.key, path: path, ext: ext, method: method, argsJSON: argsJSON)
    }

    /// 触发加载源并调用 init(ext)（runner 在首次 call 时完成初始化的缓存）。
    func initialize() async throws {
        _ = try await call("init", args: [])
    }

    func categories() async throws -> [CmsCategory] {
        let json = try await call("home", args: [true])
        return JSSpiderParser.categories(fromJSON: json)
    }

    func videos(categoryId: String?, page: Int, keyword: String? = nil) async throws -> [CmsVideo] {
        if let keyword = keyword, !keyword.isEmpty {
            let json = try await call("search", args: [keyword, false, String(page)])
            return JSSpiderParser.videos(fromJSON: json, siteKey: site.key)
        }
        let json = try await call("category", args: [categoryId ?? "", String(page), false, [String: String]()])
        return JSSpiderParser.videos(fromJSON: json, siteKey: site.key)
    }

    func detail(id: String) async throws -> CmsVideo {
        let json = try await call("detail", args: [id])
        guard let video = JSSpiderParser.detail(fromJSON: json, siteKey: site.key) else { throw CmsError.empty }
        return video
    }

    /// 解析某集的真实播放地址（`playerContent`）。
    func player(flag: String, id: String) async throws -> (url: String, parse: Int, headers: [String: String]) {
        let json = try await call("player", args: [flag, id, [String]()])
        guard let result = JSSpiderParser.player(fromJSON: json) else { throw CmsError.empty }
        return result
    }
}
