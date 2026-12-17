import Foundation

/// csp_ 爬虫源的响应映射（对应 FongMi CatVod Spider 的返回 JSON 约定）。
///
/// 约定（与原包 tvbox_js 宿主一致）：
/// - `homeVideo` / `homeVod`：`{"class":[{"type_id","type_name"}],"list":[vod...]}`
/// - `categoryContent`：`{"list":[vod...],"page","pagecount","limit","total"}`
/// - `detailContent`：`{"list":[vod...]}`
/// - `searchContent`：`{"list":[vod...]}`
/// - `playerContent`：`{"parse":0,"playUrl":"...","url":"...","header":{...}}`
///
/// 纯解析逻辑，不依赖网络，可独立单测。
enum JSSpiderParser {
    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    static func categories(fromJSON json: String) -> [CmsCategory] {
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        let arr = obj["class"] as? [Any] ?? []
        var out: [CmsCategory] = []
        for it in arr {
            guard let d = it as? [String: Any] else { continue }
            let id = str(d["type_id"])
            let name = str(d["type_name"])
            if id.isEmpty && name.isEmpty { continue }
            out.append(CmsCategory(id: id.isEmpty ? name : id, name: name.isEmpty ? id : name, parentId: str(d["type_pid"])))
        }
        return out
    }

    static func videos(fromJSON json: String, siteKey: String) -> [CmsVideo] {
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        let arr = obj["list"] as? [Any] ?? []
        var out: [CmsVideo] = []
        for item in arr {
            if let d = item as? [String: Any] {
                let v = CmsParser.video(from: d, siteKey: siteKey)
                if !v.name.isEmpty { out.append(v) }
            }
        }
        return out
    }

    static func detail(fromJSON json: String, siteKey: String) -> CmsVideo? {
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let arr = obj["list"] as? [Any] ?? []
        if let first = arr.first as? [String: Any] {
            let v = CmsParser.video(from: first, siteKey: siteKey)
            if !v.name.isEmpty || !v.id.isEmpty { return v }
        }
        return nil
    }

    static func player(fromJSON json: String) -> (url: String, parse: Int, headers: [String: String])? {
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var url = str(obj["url"])
        if url.isEmpty { url = str(obj["playUrl"]) }
        guard !url.isEmpty else { return nil }
        var headers: [String: String] = [:]
        if let h = obj["header"] as? [String: Any] {
            for (k, v) in h { headers[k] = str(v) }
        }
        let parse = (obj["parse"] as? NSNumber)?.intValue ?? 0
        return (url, parse, headers)
    }
}
