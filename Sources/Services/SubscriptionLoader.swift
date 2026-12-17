import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum SubscriptionLoader {
    enum LoadError: LocalizedError {
        case badURL
        case http(Int)
        case empty
        var errorDescription: String? {
            switch self {
            case .badURL: return "订阅地址或本地路径格式不正确"
            case .http(let code): return "订阅服务器返回 HTTP \(code)"
            case .empty: return "订阅内容为空"
            }
        }
    }

    static func load(urlString: String) async throws -> TVBoxConfig {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LoadError.empty }
        var text: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            guard let url = URL(string: trimmed) else { throw LoadError.badURL }
            var req = URLRequest(url: url)
            req.timeoutInterval = 25
            req.setValue(CmsClient.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw LoadError.http(http.statusCode)
            }
            guard !data.isEmpty else { throw LoadError.empty }
            text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        } else if trimmed.hasPrefix("{") {
            text = trimmed
        } else {
            let path = trimmed.hasPrefix("file://") ? (URL(string: trimmed)?.path ?? trimmed) : trimmed
            guard FileManager.default.fileExists(atPath: path) else { throw LoadError.badURL }
            text = try String(contentsOfFile: path, encoding: .utf8)
        }
        return try TVBoxConfigParser.parse(text: text)
    }
}
