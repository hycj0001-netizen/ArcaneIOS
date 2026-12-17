import Foundation

/// 节目单条目（对应 `LiveScreensKt` 的「节目单 / EPG」）。
struct EpgProgram: Codable, Hashable {
    let title: String
    let start: Date
    let end: Date
}

/// 频道节目单（按频道名索引）。
struct EpgChannel: Codable, Hashable {
    let channelName: String
    var programs: [EpgProgram]
}

/// EPG 解析（支持 TVBox/FongMi 常见的 XMLTV 格式 `<tv><programme channel start stop>`）。
enum EpgParser {
    /// 解析 XMLTV 文本 → 频道名 → 节目列表（按开始时间升序）。
    static func parse(xmltv text: String) -> [String: [EpgProgram]] {
        var result: [String: [EpgProgram]] = [:]
        // 频道名映射：<channel id="cctv1"><display-name>央视一套</display-name></channel>
        var idToName: [String: String] = [:]
        let channelRe = try? NSRegularExpression(pattern: "<channel[^>]*id=\"([^\"]+)\"[^>]*>\\s*<display-name[^>]*>([^<]+)</display-name>")
        if let re = channelRe {
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if m.numberOfRanges >= 3 {
                    let id = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                    let name = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                    if !id.isEmpty && !name.isEmpty { idToName[id] = name }
                }
            }
        }
        let progRe = try? NSRegularExpression(pattern: "<programme[^>]*channel=\"([^\"]+)\"[^>]*start=\"([^\"]+)\"[^>]*stop=\"([^\"]+)\"[^>]*>([\\s\\S]*?)</programme>")
        if let re = progRe {
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard m.numberOfRanges >= 5 else { continue }
                let channelId = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let startStr = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                let stopStr = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
                let body = ns.substring(with: m.range(at: 4))
                guard let start = parseDate(startStr), let end = parseDate(stopStr) else { continue }
                let title = extractTitle(body)
                if title.isEmpty { continue }
                let name = idToName[channelId] ?? channelId
                result[name, default: []].append(EpgProgram(title: title, start: start, end: end))
            }
        }
        for key in result.keys {
            result[key]?.sort { $0.start < $1.start }
        }
        return result
    }

    /// 解析 `20261217120000 +0800` 或 `20261217120000`。
    static func parseDate(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 14 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyyMMddHHmmss"
        let prefix = String(s.prefix(14))
        guard let date = formatter.date(from: prefix) else { return nil }
        // 若带时区偏移（如 +0800）则按偏移调整
        if s.count >= 19 {
            let tzPart = String(s.suffix(5))
            if let sign = tzPart.first, sign == "+" || sign == "-",
               let hh = Int(tzPart.dropFirst().prefix(2)), let mm = Int(tzPart.suffix(2)) {
                let offset = (hh * 60 + mm) * 60 * (sign == "+" ? 1 : -1)
                return date.addingTimeInterval(TimeInterval(8 * 3600 - offset))
            }
        }
        return date
    }

    private static func extractTitle(_ body: String) -> String {
        if let re = try? NSRegularExpression(pattern: "<title[^>]*>([^<]+)</title>") {
            let ns = body as NSString
            if let m = re.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 {
                return decodeEntities(ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces))
            }
        }
        return ""
    }

    private static func decodeEntities(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: "&amp;", with: "&")
        t = t.replacingOccurrences(of: "&lt;", with: "<")
        t = t.replacingOccurrences(of: "&gt;", with: ">")
        t = t.replacingOccurrences(of: "&quot;", with: "\"")
        t = t.replacingOccurrences(of: "&#39;", with: "'")
        return t
    }

    /// 取某频道在指定时刻正在播放的节目；没有则返回 nil。
    static func currentProgram(channelName: String, from epg: [String: [EpgProgram]], at date: Date = Date()) -> EpgProgram? {
        guard let key = matchChannel(channelName: channelName, in: epg), let list = epg[key] else { return nil }
        return list.first { $0.start <= date && date < $0.end }
    }

    /// 模糊匹配频道名（完全相等 → 包含 → 去空格后包含）。
    static func matchChannel(channelName: String, in epg: [String: [EpgProgram]]) -> String? {
        let target = channelName.trimmingCharacters(in: .whitespaces)
        if epg[target] != nil { return target }
        let compactTarget = target.replacingOccurrences(of: " ", with: "")
        for key in epg.keys {
            if key.contains(target) || target.contains(key) { return key }
        }
        for key in epg.keys {
            let compactKey = key.replacingOccurrences(of: " ", with: "")
            if compactKey.contains(compactTarget) || compactTarget.contains(compactKey) { return key }
        }
        return nil
    }

    static func formatTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}
