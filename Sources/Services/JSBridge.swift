import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 对原包 `assets/node/tvbox_js/host.js` 的 Swift 侧桥接（M3：TVBox JS 爬虫源）。
///
/// 原宿主是一个本地 HTTP 服务（契约以 worker.js / host.js 源码为准）：
///   - `POST /rpc`（header `x-catpaw-token`）
///   - body：`{key, api, identity, extend, method, args}`（Android `NodeHost.javaScriptPacket` 同一结构：
///     入口带 `key / identity / api / extend`，每次调用再加 `method` 与 `args`）。
///   - `api` 必须是 JS 脚本地址：`http(s)://...js` 或 `file:`（本地脚本，需宿主环境允许）。
///   - `method` 是短名：`init / home / category / detail / search / play`（不是 Java 类名）。
///   - `extend` 是顶层字段（init 的初始化参数，worker 用它创建 spider）；`args` 随方法不同。
///   - 返回 `{data}` 或 HTTP 500 `{error}`。
///
/// Swift 侧需要：
///   1. 监听 Node 宿主上报的 `catpawJsPort` / token（由 mac-host.js 经 /msg 转发）
///   2. 用本类调用 `/rpc` 完成 init / home / category / detail / search / play
struct JSHostInfo: Equatable {
    var port: Int
    var token: String
    var proxyPort: Int?
}

final class JSBridge {
    private(set) var host: JSHostInfo?
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    var isReady: Bool { host != nil }

    func attach(port: Int, token: String) {
        host = JSHostInfo(port: port, token: token, proxyPort: nil)
    }

    func detach() {
        host = nil
    }

    enum BridgeError: LocalizedError {
        case notRunning
        case rpc(String)
        case badResponse

        var errorDescription: String? {
            switch self {
            case .notRunning: return "JS 运行时尚未就绪"
            case .rpc(let message): return "爬虫返回错误：\(message)"
            case .badResponse: return "爬虫返回了无法识别的数据"
            }
        }
    }

    /// 调用 `/rpc`，返回 `data` 字段的原始 JSON 字符串（与宿主 `{data}` 一致）。
    /// - `extend`：仅 init 需要，作为顶层字段发给宿主（worker 用它创建 spider）。
    /// - `identity`：同一站点状态下发 identity，Android 端为 `siteKey|api`，会参与本地缓存/存储命名。
    func call(key: String, api: String, method: String, args: [Any] = [], identity: String? = nil, extend: Any? = nil) async throws -> String {
        guard let host = host else { throw BridgeError.notRunning }
        guard let url = URL(string: "http://127.0.0.1:\(host.port)/rpc") else { throw BridgeError.badResponse }

        var payload: [String: Any] = ["key": key, "api": api, "method": method, "args": args]
        if let identity = identity, !identity.isEmpty { payload["identity"] = identity }
        if let extend = extend { payload["extend"] = extend }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(host.token, forHTTPHeaderField: "x-catpaw-token")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await session.data(for: req)
        // 宿主（tvbox_js/host.js）失败时返回 HTTP 500 + `{error: message}`，先解析 error 再按状态码报错
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let error = obj?["error"] as? String, !error.isEmpty {
            throw BridgeError.rpc(error)
        }
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            if http.statusCode == 403 { throw BridgeError.rpc("token 校验失败（403）") }
            throw BridgeError.rpc("HTTP \(http.statusCode)")
        }
        guard let obj = obj else {
            throw BridgeError.badResponse
        }
        guard let d = obj["data"] else { throw BridgeError.badResponse }
        if let s = d as? String { return s }
        if JSONSerialization.isValidJSONObject(d),
           let out = try? JSONSerialization.data(withJSONObject: d),
           let s = String(data: out, encoding: .utf8) { return s }
        return ""
    }

    private static func identity(key: String, api: String) -> String { key + "|" + api }

    // MARK: - 爬虫生命周期（真实 tvbox_js/host.js + worker.js 契约：短名 method）

    /// 初始化：方法名 `init`，初始化参数走顶层 `extend` 字段（args 为空）。
    func initSource(key: String, api: String, ext: String) async throws -> String {
        try await call(key: key, api: api, method: "init", args: [],
                       identity: Self.identity(key: key, api: api), extend: ext)
    }

    /// 首页：方法名 `home`，args = [filter]（布尔）。
    func homeVideo(key: String, api: String, filter: Bool) async throws -> String {
        try await call(key: key, api: api, method: "home", args: [filter],
                       identity: Self.identity(key: key, api: api))
    }

    func homeVod(key: String, api: String) async throws -> String {
        try await call(key: key, api: api, method: "homeVod", args: [],
                       identity: Self.identity(key: key, api: api))
    }

    /// 分类：方法名 `category`，args = [tid, "page", filter, extend字典]。
    func categoryContent(key: String, api: String, tid: String, page: Int, filter: Bool = false, extend: [String: String] = [:]) async throws -> String {
        try await call(key: key, api: api, method: "category", args: [tid, String(page), filter, extend],
                       identity: Self.identity(key: key, api: api))
    }

    /// 详情：方法名 `detail`，args = [ids]。
    func detailContent(key: String, api: String, ids: [String]) async throws -> String {
        try await call(key: key, api: api, method: "detail", args: [ids],
                       identity: Self.identity(key: key, api: api))
    }

    /// 搜索：方法名 `search`，args = [keyword, quick, "page"]。
    func searchContent(key: String, api: String, keyword: String, quick: Bool = false, page: Int = 1) async throws -> String {
        try await call(key: key, api: api, method: "search", args: [keyword, quick, String(page)],
                       identity: Self.identity(key: key, api: api))
    }

    /// 播放：方法名 `play`，args = [flag, id, [], vipFlags]。
    func playerContent(key: String, api: String, flag: String, id: String, vipFlags: [String] = []) async throws -> String {
        try await call(key: key, api: api, method: "play", args: [flag, id, [] as [Any], vipFlags],
                       identity: Self.identity(key: key, api: api))
    }
}
