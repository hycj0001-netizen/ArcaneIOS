import Foundation

struct LiveChannel: Identifiable, Hashable, Codable {
    let name: String
    let url: String
    let group: String
    let logo: String
    let index: Int

    var id: Int { index }

    init(name: String, url: String, group: String = "", logo: String = "", index: Int = 0) {
        self.name = name
        self.url = url
        self.group = group
        self.logo = logo
        self.index = index
    }
}

/// 直播订阅（对应 `LiveScreensKt` 的「直播订阅 / 直播管理」）。
struct LiveSubscription: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var url: String
}

/// 直播订阅持久化（UserDefaults JSON）。
enum LiveSubscriptionStore {
    static let key = "arcane.liveSubscriptions.v1"

    static func load() -> [LiveSubscription] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([LiveSubscription].self, from: data) else { return [] }
        return saved
    }

    static func save(_ list: [LiveSubscription]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// 校验直播订阅地址：支持 http/https、本地文件路径或 M3U/TXT 文本（以 #EXTM3U / #genre# 开头）。
    static func validate(url: String) -> Bool {
        let s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return false }
        if s.hasPrefix("http://") || s.hasPrefix("https://") { return URL(string: s) != nil }
        if s.hasPrefix("/") { return true }
        if s.hasPrefix("#EXTM3U") || s.contains("#genre#") || s.contains("#EXTINF") { return true }
        return false
    }
}

/// 直播源文本解析：兼容 M3U(#EXTINF) 与 TVBox/DIYP 的 `分组,#genre#` TXT 格式。
enum LiveParser {
    static func parse(text: String) -> [LiveChannel] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        let raw: [LiveChannel]
        if t.contains("#EXTINF") || t.hasPrefix("#EXTM3U") {
            raw = parseM3U(t)
        } else {
            raw = parseTXT(t)
        }
        var seen = Set<String>()
        var out: [LiveChannel] = []
        for var ch in raw {
            let key = ch.group + "|" + ch.name + "|" + ch.url
            if seen.contains(key) { continue }
            seen.insert(key)
            ch = LiveChannel(name: ch.name, url: ch.url, group: ch.group, logo: ch.logo, index: out.count)
            out.append(ch)
        }
        return out
    }

    private static func attr(_ key: String, in line: String) -> String {
        guard let r = line.range(of: key + "=\"") else { return "" }
        let rest = line[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return "" }
        return String(rest[..<end])
    }

    private static func parseM3U(_ text: String) -> [LiveChannel] {
        var channels: [LiveChannel] = []
        var pending: (name: String, group: String, logo: String)?
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTINF") {
                var name = ""
                if let comma = line.range(of: ",", options: .backwards) {
                    name = String(line[comma.upperBound...]).trimmingCharacters(in: .whitespaces)
                }
                pending = (name, attr("group-title", in: line), attr("tvg-logo", in: line))
            } else if line.hasPrefix("#") {
                continue
            } else {
                if let p = pending {
                    if !p.name.isEmpty && !line.isEmpty {
                        channels.append(LiveChannel(name: p.name, url: line, group: p.group, logo: p.logo))
                    }
                    pending = nil
                } else if line.hasPrefix("http://") || line.hasPrefix("https://") {
                    let last = URL(string: line)?.lastPathComponent ?? ""
                    channels.append(LiveChannel(name: last.isEmpty ? "频道" : last, url: line, group: "", logo: ""))
                }
            }
        }
        return channels
    }

    private static func parseTXT(_ text: String) -> [LiveChannel] {
        var channels: [LiveChannel] = []
        var group = ""
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.contains(",#genre#") {
                group = (line.components(separatedBy: ",").first ?? "").trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let comma = line.firstIndex(of: ",") else { continue }
            let name = String(line[..<comma]).trimmingCharacters(in: .whitespaces)
            let urls = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            // 同一频道可挂多个源（以 # 分隔），取第一个合法地址
            let first = urls.components(separatedBy: "#")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { $0.hasPrefix("http://") || $0.hasPrefix("https://") } ?? ""
            if name.isEmpty || first.isEmpty { continue }
            channels.append(LiveChannel(name: name, url: first, group: group, logo: ""))
        }
        return channels
    }
}
