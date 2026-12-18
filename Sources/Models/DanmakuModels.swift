import Foundation

/// 弹幕条目（对应 `PlaybackDanmakuKt` / `DanmakuColorSettingsKt`）。
struct DanmakuComment: Identifiable, Hashable {
    let id: Int
    /// 出现时间（秒，从视频开头算）。
    let time: Double
    /// 1-3 滚动弹幕，4 底部弹幕，5 顶部弹幕。
    let mode: Int
    /// RGB 颜色（0xRRGGBB）。
    let color: UInt32
    let text: String
    let fontSize: Int

    var isScrolling: Bool { mode <= 3 }
    var isTop: Bool { mode == 5 }
    var isBottom: Bool { mode == 4 }
}

/// 弹幕解析：支持 B 站 XML（`<d p="时间,模式,字号,颜色,时间戳,弹幕池,用户hash,行号">文本</d>`）
/// 与简单 JSON 数组（`[{"time":..,"mode":..,"color":..,"text":..}]`）。纯逻辑可单测。
enum DanmakuParser {
    static func parse(_ text: String) -> [DanmakuComment] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("[") || t.hasPrefix("{") {
            return parseJSON(t)
        }
        return parseXML(t)
    }

    /// 解析 B 站 XML 弹幕。
    static func parseXML(_ xml: String) -> [DanmakuComment] {
        var out: [DanmakuComment] = []
        guard let re = try? NSRegularExpression(pattern: "<d\\s+p=\"([^\"]+)\"[^>]*>([\\s\\S]*?)</d>") else { return [] }
        let ns = xml as NSString
        var nextId = 0
        for m in re.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            guard m.numberOfRanges >= 3 else { continue }
            let p = ns.substring(with: m.range(at: 1))
            let rawText = ns.substring(with: m.range(at: 2))
            let fields = p.components(separatedBy: ",")
            guard let time = Double(fields.first ?? "") else { continue }
            let mode = fields.count > 1 ? (Int(fields[1]) ?? 1) : 1
            let fontSize = fields.count > 2 ? (Int(fields[2]) ?? 25) : 25
            let color = fields.count > 3 ? (UInt32(fields[3]) ?? 0xFFFFFF) : 0xFFFFFF
            let text = decodeEntities(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            out.append(DanmakuComment(id: nextId, time: time, mode: mode, color: color & 0xFFFFFF, text: text, fontSize: fontSize))
            nextId += 1
        }
        return out.sorted { $0.time < $1.time }
    }

    /// 解析 JSON 弹幕数组。
    static func parseJSON(_ json: String) -> [DanmakuComment] {
        guard let data = json.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        var out: [DanmakuComment] = []
        var nextId = 0
        for d in arr {
            let text = (d["text"] as? String) ?? (d["content"] as? String) ?? ""
            guard !text.isEmpty else { continue }
            let time = (d["time"] as? NSNumber)?.doubleValue ?? 0
            let mode = (d["mode"] as? NSNumber)?.intValue ?? 1
            let fontSize = (d["fontSize"] as? NSNumber)?.intValue ?? 25
            let color: UInt32
            if let c = d["color"] as? String, let parsed = UInt32(c.replacingOccurrences(of: "#", with: ""), radix: 16) {
                color = parsed
            } else {
                color = UInt32((d["color"] as? NSNumber)?.intValue ?? 0xFFFFFF) & 0xFFFFFF
            }
            out.append(DanmakuComment(id: nextId, time: time, mode: mode, color: color, text: text, fontSize: fontSize))
            nextId += 1
        }
        return out.sorted { $0.time < $1.time }
    }

    /// 当前时间点应显示的弹幕（滚动弹幕存活 window 秒，顶部/底部弹幕存活 4 秒）。
    static func active(_ comments: [DanmakuComment], at time: Double, window: Double = 8.0) -> [DanmakuComment] {
        guard time.isFinite else { return [] }
        return comments.filter { c in
            let life = c.isScrolling ? window : 4.0
            return time >= c.time && time < c.time + life
        }
    }

    /// 弹幕进度（0~1）：当前时间在弹幕存活期内的比例。
    static func progress(_ comment: DanmakuComment, at time: Double, window: Double = 8.0) -> Double {
        let life = comment.isScrolling ? window : 4.0
        guard life > 0 else { return 1 }
        return min(1, max(0, (time - comment.time) / life))
    }

    static func decodeEntities(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: "&amp;", with: "&")
        t = t.replacingOccurrences(of: "&lt;", with: "<")
        t = t.replacingOccurrences(of: "&gt;", with: ">")
        t = t.replacingOccurrences(of: "&quot;", with: "\"")
        t = t.replacingOccurrences(of: "&#39;", with: "'")
        t = t.replacingOccurrences(of: "&apos;", with: "'")
        return t
    }
}

/// 在线弹幕 API 工具（对应 `PlaybackDanmakuKt` 的弹幕 API 配置）。
enum DanmakuTools {
    /// 从集名解析集号，解析失败按第 1 集。
    static func episodeNumber(from raw: String) -> Int {
        EpisodeNameTools.number(from: raw) ?? 1
    }

    /// 根据模板生成弹幕请求地址：支持 `{name}`（片名）与 `{episode}`（集号）占位符。
    static func apiURL(template: String, name: String, episode: String) -> URL? {
        let t = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=?+"))
        let encodedName = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
        var s = t.replacingOccurrences(of: "{name}", with: encodedName)
        s = s.replacingOccurrences(of: "{episode}", with: String(episodeNumber(from: episode)))
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }
}

/// 弹幕显示设置（UserDefaults）。
enum DanmakuSettings {
    static let enabledKey = "arcane.danmaku.enabled"
    static let opacityKey = "arcane.danmaku.opacity"
    static let speedKey = "arcane.danmaku.window"
    static let scaleKey = "arcane.danmaku.scale"
    static let apiTemplateKey = "arcane.danmaku.apiTemplate"

    /// 弹幕 API 模板地址（例如 `https://host/api?name={name}&episode={episode}`）。
    static var apiTemplate: String {
        get { UserDefaults.standard.string(forKey: apiTemplateKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: apiTemplateKey) }
    }

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// 弹幕不透明度（0.2~1.0）。
    static var opacity: Double {
        get {
            let v = UserDefaults.standard.double(forKey: opacityKey)
            return v > 0 ? min(1, v) : 0.9
        }
        set { UserDefaults.standard.set(min(1, max(0.2, newValue)), forKey: opacityKey) }
    }

    /// 滚动弹幕穿过屏幕的秒数（越大越慢）。
    static var scrollWindow: Double {
        get {
            let v = UserDefaults.standard.double(forKey: speedKey)
            return v >= 3 ? v : 8.0
        }
        set { UserDefaults.standard.set(max(3, min(16, newValue)), forKey: speedKey) }
    }

    /// 字号缩放（0.6~1.6）。
    static var scale: Double {
        get {
            let v = UserDefaults.standard.double(forKey: scaleKey)
            return v > 0 ? min(1.6, v) : 1.0
        }
        set { UserDefaults.standard.set(min(1.6, max(0.6, newValue)), forKey: scaleKey) }
    }
}
