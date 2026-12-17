import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

enum CmsError: LocalizedError {
    case badEndpoint
    case badResponse
    case http(Int)
    case empty

    var errorDescription: String? {
        switch self {
        case .badEndpoint: return "站点 API 地址无效"
        case .badResponse: return "源站返回了无法识别的数据格式"
        case .http(let code): return "源站返回 HTTP \(code)"
        case .empty: return "源站没有返回数据"
        }
    }
}

/// TVBox / FongMi 采集接口的纯解析逻辑（不依赖网络，可独立单测）。
enum CmsParser {
    static func looksLikeXML(_ data: Data) -> Bool {
        let head = (String(data: data.prefix(200), encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return head.hasPrefix("<")
    }

    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    static func stripHTML(_ s: String) -> String {
        var t = s
        // 块级标签与折行保留为换行，其余行内标签直接去掉，避免把句子拆断
        t = t.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)</(p|div|li|tr|h[1-6])>", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "&nbsp;", with: " ")
        t = t.replacingOccurrences(of: "&amp;", with: "&")
        t = t.replacingOccurrences(of: "&lt;", with: "<")
        t = t.replacingOccurrences(of: "&gt;", with: ">")
        t = t.replacingOccurrences(of: "&quot;", with: "\"")
        let lines = t.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func video(from d: [String: Any], siteKey: String) -> CmsVideo {
        let from = str(d["vod_play_from"])
        let urlStr = str(d["vod_play_url"])
        let (froms, eps) = parsePlay(playFrom: from, playUrl: urlStr)
        var lines = froms
        if lines.count < eps.count {
            for i in lines.count..<eps.count { lines.append("线路\(i + 1)") }
        }
        if lines.count > eps.count { lines = Array(lines.prefix(eps.count)) }
        let id = str(d["vod_id"])
        let name = str(d["vod_name"])
        let remark = str(d["vod_remarks"])
        return CmsVideo(
            id: id.isEmpty ? name : id,
            name: name,
            pic: str(d["vod_pic"]),
            remark: remark.isEmpty ? str(d["vod_note"]) : remark,
            year: str(d["vod_year"]),
            typeName: str(d["type_name"]),
            area: str(d["vod_area"]),
            lang: str(d["vod_lang"]),
            actor: str(d["vod_actor"]),
            director: str(d["vod_director"]),
            content: stripHTML(str(d["vod_content"])),
            playFrom: lines,
            episodes: eps,
            siteKey: siteKey
        )
    }

    /// 解析 `vod_play_from` 与 `vod_play_url`（格式：`集名$地址#集名$地址$$$下一线路...`）。
    static func parsePlay(playFrom: String, playUrl: String) -> ([String], [[CmsEpisode]]) {
        let froms = playFrom.components(separatedBy: "$$$")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let groups = playUrl.components(separatedBy: "$$$")
        var result: [[CmsEpisode]] = []
        for g in groups {
            var eps: [CmsEpisode] = []
            let parts = g.components(separatedBy: "#")
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            for (idx, part) in parts.enumerated() {
                let p = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if let r = p.range(of: "$") {
                    let name = String(p[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let url = String(p[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !url.isEmpty {
                        eps.append(CmsEpisode(name: name.isEmpty ? "第\(idx + 1)集" : name, url: url))
                    }
                } else if p.hasPrefix("http://") || p.hasPrefix("https://") || p.hasPrefix("//") {
                    let name = parts.count == 1 ? "正片" : "第\(idx + 1)集"
                    eps.append(CmsEpisode(name: name, url: p.hasPrefix("//") ? "https:" + p : p))
                }
            }
            result.append(eps)
        }
        return (froms, result)
    }
}

// MARK: - XML 采集解析（<class><ty id>...、<video>...</video>）

final class CmsXMLParser: NSObject, XMLParserDelegate {
    var categories: [CmsCategory] = []
    var videos: [CmsVideo] = []

    private let siteKey: String
    private var text = ""
    private var inVideo = false
    private var fields: [String: String] = [:]
    private var playFlags: [String] = []
    private var playTexts: [String] = []
    private var currentDDFlag = ""
    private var tyId = ""

    init(siteKey: String) {
        self.siteKey = siteKey
        super.init()
    }

    func parse(_ data: Data) throws {
        let p = XMLParser(data: data)
        p.delegate = self
        p.shouldProcessNamespaces = false
        if !p.parse() {
            throw p.parserError ?? CmsError.badResponse
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = elementName.lowercased()
        text = ""
        switch name {
        case "video":
            inVideo = true
            fields = [:]
            playFlags = []
            playTexts = []
        case "ty":
            tyId = attributeDict["id"] ?? ""
        case "dd":
            currentDDFlag = attributeDict["flag"] ?? ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) { text += s }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.lowercased()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == "ty" {
            if !t.isEmpty {
                categories.append(CmsCategory(id: tyId.isEmpty ? t : tyId, name: t, parentId: ""))
            }
            text = ""
            return
        }
        if inVideo {
            switch name {
            case "id":
                if fields["id"]?.isEmpty ?? true { fields["id"] = t }
            case "name":
                fields["name"] = t
            case "pic":
                fields["pic"] = t
            case "note":
                fields["note"] = t
            case "year":
                fields["year"] = t
            case "type":
                fields["type"] = t
            case "area":
                fields["area"] = t
            case "lang":
                fields["lang"] = t
            case "actor":
                fields["actor"] = t
            case "director":
                fields["director"] = t
            case "des":
                fields["des"] = t
            case "dd":
                if !t.isEmpty {
                    let flag = currentDDFlag.isEmpty ? "线路\(playFlags.count + 1)" : currentDDFlag
                    playFlags.append(flag)
                    playTexts.append(t)
                }
            case "video":
                inVideo = false
                var (lines, eps) = CmsParser.parsePlay(playFrom: playFlags.joined(separator: "$$$"), playUrl: playTexts.joined(separator: "$$$"))
                if lines.count < eps.count {
                    for i in lines.count..<eps.count { lines.append("线路\(i + 1)") }
                }
                if lines.count > eps.count { lines = Array(lines.prefix(eps.count)) }
                let name = fields["name"] ?? ""
                if !name.isEmpty {
                    let fid = fields["id"] ?? ""
                    videos.append(CmsVideo(
                        id: fid.isEmpty ? name : fid,
                        name: name,
                        pic: fields["pic"] ?? "",
                        remark: fields["note"] ?? "",
                        year: fields["year"] ?? "",
                        typeName: fields["type"] ?? "",
                        area: fields["area"] ?? "",
                        lang: fields["lang"] ?? "",
                        actor: fields["actor"] ?? "",
                        director: fields["director"] ?? "",
                        content: CmsParser.stripHTML(fields["des"] ?? ""),
                        playFrom: lines,
                        episodes: eps,
                        siteKey: siteKey
                    ))
                }
            default:
                break
            }
        }
        text = ""
    }
}
