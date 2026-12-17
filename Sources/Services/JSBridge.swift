import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 对原包 `assets/node/tvbox_js/host.js` 的 Swift 侧桥接（M3：csp_ 爬虫源）。
///
/// 原宿主是一个本地 HTTP 服务：
///   - `POST /rpc`（header `x-catpaw-token`）body 为 `{key, api, identity?, method, args}`，返回 `{data}` 或 `{error}`
///   - 启动后通过 `report({action:'catpawJsPort', port, token})` 上报端口与 token
///   - `/proxy?source=<key>&...` 代理爬虫的流式请求
///
/// Swift 侧需要：
///   1. 监听 Node 宿主上报的 `catpawJsPort` / `catpawToken`（由 mac-host.js 经 /msg 转发或 stdout 解析）
///   2. 用本类调用 `/rpc` 完成 init / homeVideo / categoryContent / detailContent / searchContent / playerContent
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
            case .notRunning: return "JS 运行时尚未启动"
            case .rpc(let message): return "爬虫返回错误：\(message)"
            case .badResponse: return "爬虫返回了无法识别的数据"
            }
        }
    }

    /// 调用 `/rpc`，返回 `data` 字段的原始 JSON 字符串（与宿主 `{data}` 一致）。
    func call(key: String, api: String, method: String, args: [Any] = [], identity: String? = nil) async throws -> String {
        guard let host = host else { throw BridgeError.notRunning }
        guard let url = URL(string: "http://127.0.0.1:\(host.port)/rpc") else { throw BridgeError.badResponse }

        var payload: [String: Any] = ["key": key, "api": api, "method": method, "args": args]
        if let identity = identity, !identity.isEmpty { payload["identity"] = identity }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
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

    // MARK: - 爬虫生命周期（对应 CatVod Spider 方法名）

    func initSource(key: String, api: String, ext: String) async throws -> String {
        try await call(key: key, api: api, method: "init", args: [ext])
    }

    func homeVideo(key: String, api: String, filter: Bool) async throws -> String {
        try await call(key: key, api: api, method: "homeVideo", args: [filter])
    }

    func homeVod(key: String, api: String) async throws -> String {
        try await call(key: key, api: api, method: "homeVod")
    }

    func categoryContent(key: String, api: String, tid: String, page: Int, filter: Bool = false, extend: [String: String] = [:]) async throws -> String {
        try await call(key: key, api: api, method: "categoryContent", args: [tid, String(page), filter, extend])
    }

    func detailContent(key: String, api: String, ids: [String]) async throws -> String {
        try await call(key: key, api: api, method: "detailContent", args: [ids])
    }

    func searchContent(key: String, api: String, keyword: String, quick: Bool = false) async throws -> String {
        try await call(key: key, api: api, method: "searchContent", args: [keyword, quick])
    }

    func playerContent(key: String, api: String, flag: String, id: String) async throws -> String {
        try await call(key: key, api: api, method: "playerContent", args: [flag, id])
    }
}
