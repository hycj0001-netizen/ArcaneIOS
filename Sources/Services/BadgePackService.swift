import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 线路徽章包远程订阅（对应 `MediaBadgeStore` 的更新订阅 / 重新下载：改已存地址后重新拉取规则集）。
enum BadgePackService {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    /// 从订阅地址拉取 JSON，校验是有效徽章包后写入本地缓存（优先于内置离线规则）。
    /// 失败时保留原有规则（内置或上次成功下载的缓存）。
    @discardableResult
    static func fetchPack(urlString: String, packID: String) async throws -> BadgePack {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else { throw BadgePackServiceError.badURL }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw BadgePackServiceError.http(http.statusCode)
        }
        guard let pack = try? BadgePackCodec.decode(data), !pack.filters.isEmpty else {
            throw BadgePackServiceError.invalidPack
        }
        guard BadgePackStore.saveDownloadedPack(packID: packID, data: data) != nil else {
            throw BadgePackServiceError.saveFailed
        }
        return pack
    }
}

enum BadgePackServiceError: LocalizedError {
    case badURL
    case http(Int)
    case invalidPack
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .badURL: return "订阅地址无效（仅支持 http/https）"
        case .http(let code): return "订阅服务器返回 HTTP \(code)"
        case .invalidPack: return "返回内容不是有效的徽章包 JSON（需要 filters 数组）"
        case .saveFailed: return "徽章包写入本地缓存失败"
        }
    }
}
