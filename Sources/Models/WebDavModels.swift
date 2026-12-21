import Foundation

/// WebDAV 连接配置（对应 `WebDavStatusSection` / `lan`）。
struct WebDavConfig: Codable {
    var server: String = ""
    var username: String = ""
    var password: String = ""
    var remotePath: String = "/"

    static let key = "arcane.webdav.config.v1"
}

/// 局域网/WebDAV 纯逻辑（不依赖网络，可单测）。
enum WebDavTools {
    /// 校验服务器地址：必须是 http/https。
    static func validServer(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else { return false }
        return true
    }

    /// 规范化远程路径：确保以 / 开头、不以 / 结尾（根除外）。
    static func normalizePath(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "/" }
        if !s.hasPrefix("/") { s = "/" + s }
        while s.count > 1 && s.hasSuffix("/") { s = String(s.dropLast()) }
        return s
    }

    /// 拼接 WebDAV 文件 URL。
    static func fileURL(server: String, path: String) -> URL? {
        guard validServer(server) else { return nil }
        let base = server.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/$", with: "", options: .regularExpression)
        let p = normalizePath(path)
        return URL(string: base + p)
    }

    /// 是否视频文件（按扩展名）。
    static func isVideo(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return ["mp4", "mkv", "avi", "mov", "m4v", "ts", "m2ts", "flv", "wmv", "webm", "rmvb", "iso"].contains(ext)
    }

    /// 是否字幕文件。
    static func isSubtitle(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return ["srt", "ass", "ssa", "vtt", "sub"].contains(ext)
    }

    /// 状态文案。
    static func status(config: WebDavConfig) -> String {
        if !validServer(config.server) { return "未配置" }
        return config.username.isEmpty ? "已配置（匿名）" : "已配置（\(config.username)）"
    }
}

/// WebDAV 配置持久化。
enum WebDavStore {
    static func load() -> WebDavConfig {
        guard let data = UserDefaults.standard.data(forKey: WebDavConfig.key),
              let cfg = try? JSONDecoder().decode(WebDavConfig.self, from: data) else { return WebDavConfig() }
        return cfg
    }
    static func save(_ cfg: WebDavConfig) {
        if let data = try? JSONEncoder().encode(cfg) { UserDefaults.standard.set(data, forKey: WebDavConfig.key) }
    }
}
