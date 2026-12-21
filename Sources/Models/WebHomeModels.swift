import Foundation

/// 网页主页地址处理（对应 `WebHomeScreenKt` / `webhome`）。
enum WebHomeTools {
    /// 规范化用户输入的网页地址：
    /// - 空串返回 nil
    /// - http/https/file 原样保留
    /// - 看起来像域名（含点且无空格）自动补 https://
    /// - 其余返回 nil
    static func normalize(_ raw: String) -> URL? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let lower = s.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: s)
        }
        if lower.hasPrefix("file://") {
            return URL(string: s)
        }
        if !s.contains(" ") && s.contains(".") {
            return URL(string: "https://" + s)
        }
        return nil
    }

    /// 地址是否可直接用于 WKWebView 加载（http/https/file）。
    static func isLoadable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https" || scheme == "file"
    }
}
