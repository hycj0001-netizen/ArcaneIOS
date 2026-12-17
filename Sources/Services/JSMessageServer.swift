import Foundation
import Network

/// 本地 `/msg` 服务：接收 mac-host.js 内嵌模式通过 `CATPAW_DART_MSG_PORT` 上报的消息。
///
/// 原包（mac-host.js 1265-1304 行）在 nodejs-mobile 内嵌时会 POST：
///   `{"action":"catpawPort","port":<引擎端口>}`
/// 以及 `tvbox_js/host.js` 的 `report({action:'catpawJsPort', port, token})`。
/// 这里用 Network.framework 起一个极简 HTTP 服务（只绑定 127.0.0.1），把消息回调给上层。
final class JSMessageServer {
    struct Message {
        let action: String
        let port: Int?
        let token: String?
        let raw: [String: Any]
    }

    private var listener: NWListener?
    private(set) var port: UInt16 = 0
    private let queue = DispatchQueue(label: "arcane.msg-server")
    private let ready = DispatchSemaphore(value: 0)
    var onMessage: ((Message) -> Void)?

    /// 启动本地服务，返回实际监听端口（供设置 `CATPAW_DART_MSG_PORT`）。
    func start() throws -> UInt16 {
        if let l = listener { _ = l; return port }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        let l = try NWListener(using: params)
        l.newConnectionHandler = { [weak self] conn in
            self?.handle(conn)
        }
        l.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.port = l.port?.rawValue ?? 0
                self?.ready.signal()
            case .failed:
                self?.ready.signal()
            default:
                break
            }
        }
        l.start(queue: queue)
        listener = l
        _ = ready.wait(timeout: .now() + 3)
        guard port != 0 else {
            l.cancel()
            listener = nil
            throw NSError(domain: "ArcaneIOS.JSMessageServer", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法启动本地消息服务"])
        }
        return port
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, _, error in
            defer { conn.cancel() }
            if error != nil { return }
            guard let data = data, let text = String(data: data, encoding: .utf8) else { return }
            let body = Self.extractBody(from: text)
            guard let bodyData = body.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any] else {
                conn.send(content: Self.response(status: "400 Bad Request", body: "{\"ok\":false}"), completion: .contentProcessed { _ in })
                return
            }
            let action = (obj["action"] as? String) ?? ""
            let port = (obj["port"] as? NSNumber)?.intValue
            let token = obj["token"] as? String
            let msg = Message(action: action, port: port, token: token, raw: obj)
            DispatchQueue.main.async { self?.onMessage?(msg) }
            conn.send(content: Self.response(status: "200 OK", body: "{\"ok\":true}"), completion: .contentProcessed { _ in })
        }
    }

    private static func extractBody(from text: String) -> String {
        guard let r = text.range(of: "\r\n\r\n") else { return text }
        return String(text[r.upperBound...])
    }

    private static func response(status: String, body: String) -> Data {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
        return Data((head + body).utf8)
    }
}
