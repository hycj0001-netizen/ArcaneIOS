import Foundation

/// 对应 FongMi `com.fongmi.android.tv.bean.Site`（按 TVBox/FongMi 配置字段子集实现）。
struct TVBoxSite: Identifiable, Hashable {
    let key: String
    let name: String
    let api: String
    let type: Int
    let ext: String
    let jar: String
    let playUrl: String
    let searchable: Bool
    let quickSearch: Bool
    let filterable: Bool
    let hide: Bool
    let isIndex: Bool
    let styleType: String
    let styleRatio: Double
    /// 对应 FongMi `Site.header`：站点级自定义请求头（如 User-Agent、Referer、Cookie）。
    let headers: [String: String]

    var id: String { key }

    /// csp_ 内置/远程爬虫源，需要 JS/PY 运行时（M3 接入）。
    var isSpider: Bool { api.hasPrefix("csp_") || type >= 3 }

    /// 去掉 api 上的查询串/锚点（与 Android `Site.isTvBoxJs` / `isFongmiPython` 的同一规则）。
    var apiBaseWithoutQuery: String {
        var s = api
        if let idx = s.firstIndex(where: { $0 == "?" || $0 == "#" }) { s = String(s[..<idx]) }
        return s
    }

    /// TVBox JS 爬虫源：type=3 且 api 以 .js 结尾（真正的脚本地址，由内置 Node 引擎执行）。
    var isJSSource: Bool {
        type == 3 && apiBaseWithoutQuery.lowercased().hasSuffix(".js")
    }

    /// FongMi Python 源：type=3 且 api 以 .py 结尾（需要 CPython，iOS 版目前没有）。
    var isPythonSource: Bool {
        type == 3 && apiBaseWithoutQuery.lowercased().hasSuffix(".py")
    }

    /// csp_ 开头的 JAR/DEX 爬虫类名（需要 Android JVM 加载 jar，iOS 版无法执行这类源）。
    var isJarSpider: Bool {
        isSpider && api.lowercased().hasPrefix("csp_") && !isJSSource && !isPythonSource
    }

    /// 可直接通过 HTTP 采集接口（xml / json CMS）访问的站点。
    var isCms: Bool {
        if isSpider { return false }
        return api.hasPrefix("http://") || api.hasPrefix("https://")
    }

    /// csp_ 爬虫源（type>=3 或 api 以 csp_ 开头）。
    var isCsp: Bool { isSpider }
}

/// 对应 `com.fongmi.android.tv.bean.Live` 的基础字段。
struct TVBoxLive: Identifiable, Hashable {
    let name: String
    let url: String
    let ua: String
    let epg: String
    let logo: String
    let group: String
    var id: String { name + "|" + url }
}

/// 对应 `com.fongmi.android.tv.bean.Parse`。
struct TVBoxParse: Identifiable, Hashable {
    let name: String
    let type: Int
    let url: String
    let ext: String
    var id: String { name + "|" + url }
}

struct TVBoxConfig {
    var sites: [TVBoxSite] = []
    var lives: [TVBoxLive] = []
    var parses: [TVBoxParse] = []
    var flags: [String] = []
    var spider: String = ""
    var wallpaper: String = ""
    var logo: String = ""
    var notice: String = ""

    var cmsCount: Int { sites.filter { !$0.hide && $0.isCms }.count }
    var spiderCount: Int { sites.filter { !$0.hide && $0.isSpider }.count }
}

enum TVBoxConfigParser {
    enum ParseError: LocalizedError {
        case notJSON
        var errorDescription: String? { "订阅内容不是有效的 TVBox / FongMi JSON 配置" }
    }

    /// 解析订阅文本：支持纯 JSON 与 base64 包装的 JSON（TVBox 常见做法）。
    static func parse(text: String) throws -> TVBoxConfig {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.hasPrefix("{") {
            let cleaned = s.components(separatedBy: .whitespacesAndNewlines).joined()
            if let data = Data(base64Encoded: cleaned, options: [.ignoreUnknownCharacters]),
               let decoded = String(data: data, encoding: .utf8) {
                let t = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.hasPrefix("{") { s = t }
            }
        }
        guard let data = s.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ParseError.notJSON
        }

        var cfg = TVBoxConfig()
        cfg.spider = str(root["spider"])
        cfg.wallpaper = str(root["wallpaper"])
        cfg.logo = str(root["logo"])
        cfg.notice = str(root["notice"])
        cfg.flags = (root["flags"] as? [Any])?.map { str($0) } ?? []

        if let arr = root["sites"] as? [Any] {
            var seen = Set<String>()
            for item in arr {
                guard let d = item as? [String: Any] else { continue }
                let name = str(d["name"])
                let api = str(d["api"])
                var key = str(d["key"])
                if key.isEmpty { key = api.isEmpty ? name : api + "_" + name }
                if key.isEmpty || seen.contains(key) { continue }
                seen.insert(key)
                let style = d["style"] as? [String: Any] ?? [:]
                var headers: [String: String] = [:]
                if let h = d["header"] as? [String: Any] {
                    for (hk, hv) in h {
                        let s = str(hv)
                        if !s.isEmpty { headers[hk] = s }
                    }
                }
                let site = TVBoxSite(
                    key: key,
                    name: name.isEmpty ? key : name,
                    api: api,
                    type: int(d["type"]),
                    ext: rawString(d["ext"]),
                    jar: str(d["jar"]),
                    playUrl: str(d["playUrl"]),
                    searchable: flag(d["searchable"], def: 1) == 1,
                    quickSearch: flag(d["quickSearch"], def: 1) == 1,
                    filterable: flag(d["filterable"], def: 1) == 1,
                    hide: flag(d["hide"], def: 0) == 1,
                    isIndex: flag(d["indexs"], def: 0) == 1,
                    styleType: str(style["type"]),
                    styleRatio: dbl(style["ratio"], def: 1.0),
                    headers: headers
                )
                cfg.sites.append(site)
            }
        }

        if let arr = root["lives"] as? [Any] {
            for item in arr {
                guard let d = item as? [String: Any] else { continue }
                let name = str(d["name"])
                let url = str(d["url"])
                if name.isEmpty && url.isEmpty { continue }
                cfg.lives.append(TVBoxLive(
                    name: name.isEmpty ? "直播" : name,
                    url: url,
                    ua: str(d["ua"]),
                    epg: str(d["epg"]),
                    logo: str(d["logo"]),
                    group: str(d["group"])
                ))
            }
        }

        if let arr = root["parses"] as? [Any] {
            for item in arr {
                guard let d = item as? [String: Any] else { continue }
                cfg.parses.append(TVBoxParse(
                    name: str(d["name"]),
                    type: int(d["type"]),
                    url: str(d["url"]),
                    ext: rawString(d["ext"])
                ))
            }
        }

        return cfg
    }

    // MARK: - 宽松类型转换

    private static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    private static func int(_ v: Any?) -> Int {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s.trimmingCharacters(in: .whitespaces)) ?? 0 }
        return 0
    }

    private static func flag(_ v: Any?, def: Int) -> Int {
        if v == nil || v is NSNull { return def }
        return int(v)
    }

    private static func dbl(_ v: Any?, def: Double) -> Double {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String, let d = Double(s) { return d }
        return def
    }

    private static func rawString(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        if let obj = v, JSONSerialization.isValidJSONObject(obj),
           let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
           let s = String(data: d, encoding: .utf8) { return s }
        return ""
    }
}
