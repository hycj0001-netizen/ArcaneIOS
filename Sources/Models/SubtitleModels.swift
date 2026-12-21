import Foundation

/// 外挂字幕条目（对应 `SubSwitch` / `SubtitleKeep`）。
struct SubtitleCue: Identifiable, Hashable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
}

/// 外挂字幕解析：SRT / WebVTT / ASS(SSA) 时间轴。纯逻辑可单测。
enum SubtitleParser {
    /// 自动识别格式并解析。
    static func parse(_ text: String) -> [SubtitleCue] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("[Script Info]") || t.contains("[Events]") {
            return parseASS(t)
        }
        if t.hasPrefix("WEBVTT") {
            return parseVTT(t)
        }
        return parseSRT(t)
    }

    /// 解析 SRT：`序号\n00:00:01,000 --> 00:00:03,000\n文本`。
    static func parseSRT(_ text: String) -> [SubtitleCue] {
        var out: [SubtitleCue] = []
        let blocks = text.components(separatedBy: .newlines).joined(separator: "\n")
        // 用正则匹配时间行 + 其后的文本块
        guard let re = try? NSRegularExpression(pattern: "(\\d{2}:\\d{2}:\\d{2},\\d{3})\\s*-->\\s*(\\d{2}:\\d{2}:\\d{2},\\d{3})", options: .caseInsensitive) else { return [] }
        let ns = blocks as NSString
        var idx = 0
        var pos = 0
        while pos < ns.length {
            guard let m = re.firstMatch(in: blocks, range: NSRange(location: pos, length: ns.length - pos)) else { break }
            guard let start = parseTime(ns.substring(with: m.range(at: 1)), comma: true),
                  let end = parseTime(ns.substring(with: m.range(at: 2)), comma: true) else {
                pos = m.range.upperBound
                continue
            }
            // 该时间行之后到下一个时间行/序号之间的文本
            let after = m.range.upperBound
            var textEnd = ns.length
            if let next = re.firstMatch(in: blocks, range: NSRange(location: after, length: ns.length - after)) {
                textEnd = next.range.lowerBound
            }
            var body = ns.substring(with: NSRange(location: after, length: textEnd - after))
            // 去掉尾部孤立序号行（下一块序号）
            var lines = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            while let last = lines.last, last.isEmpty || Int(last) != nil { lines.removeLast() }
            let cueText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !cueText.isEmpty {
                out.append(SubtitleCue(id: idx, start: start, end: end, text: cueText))
                idx += 1
            }
            pos = textEnd > after ? textEnd : m.range.upperBound
        }
        return out
    }

    /// 解析 WebVTT：`00:00:01.000 --> 00:00:03.000`。
    static func parseVTT(_ text: String) -> [SubtitleCue] {
        var out: [SubtitleCue] = []
        guard let re = try? NSRegularExpression(pattern: "(\\d{2}:\\d{2}:\\d{2}\\.\\d{3})\\s*-->\\s*(\\d{2}:\\d{2}:\\d{2}\\.\\d{3})", options: .caseInsensitive) else { return [] }
        let ns = text as NSString
        var idx = 0
        var pos = 0
        while pos < ns.length {
            guard let m = re.firstMatch(in: text, range: NSRange(location: pos, length: ns.length - pos)) else { break }
            guard let start = parseTime(ns.substring(with: m.range(at: 1)), comma: false),
                  let end = parseTime(ns.substring(with: m.range(at: 2)), comma: false) else {
                pos = m.range.upperBound
                continue
            }
            let after = m.range.upperBound
            var textEnd = ns.length
            if let next = re.firstMatch(in: text, range: NSRange(location: after, length: ns.length - after)) {
                textEnd = next.range.lowerBound
            }
            var body = ns.substring(with: NSRange(location: after, length: textEnd - after))
            var lines = body.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && $0 != "WEBVTT" && !$0.hasPrefix("NOTE") && !$0.hasPrefix("STYLE") }
            // 时间行尾部可能有 cue 设置（align/position/line 等）留在第一行，去掉
            if let first = lines.first, first.contains("align:") || first.contains("position:") || first.contains("line:") {
                lines.removeFirst()
            }
            // 去掉cue标识行（纯数字或纯字母id）
            if let first = lines.first, isIdentifier(first) { lines.removeFirst() }
            let cueText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespaces)
            if !cueText.isEmpty {
                out.append(SubtitleCue(id: idx, start: start, end: end, text: stripTags(cueText)))
                idx += 1
            }
            pos = textEnd > after ? textEnd : m.range.upperBound
        }
        return out
    }

    /// 解析 ASS：`Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,文本`。
    static func parseASS(_ text: String) -> [SubtitleCue] {
        var out: [SubtitleCue] = []
        var idx = 0
        for line in text.components(separatedBy: .newlines) {
            let s = line.trimmingCharacters(in: .whitespaces)
            guard s.hasPrefix("Dialogue:") else { continue }
            let body = String(s.dropFirst("Dialogue:".count)).trimmingCharacters(in: .whitespaces)
            let parts = body.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 10 else { continue }
            let start = parseTime(parts[1], comma: false)
            let end = parseTime(parts[2], comma: false)
            guard let st = start, let en = end else { continue }
            // ASS 样式代码去除 {\...} 与 \N 换行
            var cueText = parts[9]
            cueText = cueText.replacingOccurrences(of: "\\{[^{}]*\\}", with: "", options: .regularExpression)
            cueText = cueText.replacingOccurrences(of: "\\N", with: "\n")
            cueText = cueText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cueText.isEmpty {
                out.append(SubtitleCue(id: idx, start: st, end: en, text: cueText))
                idx += 1
            }
        }
        return out
    }

    /// 当前时间应显示的字幕（优先匹配，最多一条；可返回多条用于双语）。
    static func active(_ cues: [SubtitleCue], at time: Double) -> [SubtitleCue] {
        guard time.isFinite else { return [] }
        return cues.filter { $0.start <= time && time < $0.end }
    }

    /// 解析时间戳 `HH:MM:SS,mmm` 或 `HH:MM:SS.mmm` 或 `H:MM:SS.cc`（ASS）。
    static func parseTime(_ raw: String, comma: Bool) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        let normalized = s.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ":")
        guard parts.count == 3,
              let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]) else { return nil }
        return h * 3600 + m * 60 + sec
    }

    private static func isIdentifier(_ s: String) -> Bool {
        if s.isEmpty { return false }
        if s.allSatisfy({ $0.isNumber }) { return true }
        // VTT cue id 常为纯字母/数字串
        return s.count <= 20 && s.allSatisfy { $0.isLetter || $0.isNumber }
    }

    private static func stripTags(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
}

/// 外挂字幕偏好（对应 `SubtitleKeep`）：字幕保持/字号/位置。
enum SubtitleSettings {
    static let enabledKey = "arcane.subtitle.enabled"
    static let sizeKey = "arcane.subtitle.size"
    static let bottomKey = "arcane.subtitle.bottom"

    static var enabled: Bool {
        get { if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }; return UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
    static var size: Double {
        get { let v = UserDefaults.standard.double(forKey: sizeKey); return v > 0 ? min(32, v) : 18 }
        set { UserDefaults.standard.set(min(32, max(10, newValue)), forKey: sizeKey) }
    }
    static var bottomOffset: Double {
        get { let v = UserDefaults.standard.double(forKey: bottomKey); return v > 0 ? v : 60 }
        set { UserDefaults.standard.set(max(20, min(200, newValue)), forKey: bottomKey) }
    }
}
