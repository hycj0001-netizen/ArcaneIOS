import Foundation

/// csp_ 爬虫源客户端：通过 `JSBridge`（/rpc）调用 TVBox JS 源方法，并把结果映射为 `CmsCategory / CmsVideo`。
/// 依赖 NodeHost 已启动且 `tvbox_js/host.js` 已上报 `catpawJsPort` + token。
final class JSSpiderClient {
    private let bridge: JSBridge

    init(bridge: JSBridge = NodeHost.shared.bridge) {
        self.bridge = bridge
    }

    var isReady: Bool { bridge.isReady }

    private static func apiFor(_ site: TVBoxSite) -> String {
        // csp_xxx → csp_xxx（宿主按 api 字符串匹配已注册的爬虫）
        site.api.isEmpty ? site.key : site.api
    }

    func categories(site: TVBoxSite) async throws -> [CmsCategory] {
        let json = try await bridge.homeVideo(key: site.key, api: Self.apiFor(site), filter: true)
        return JSSpiderParser.categories(fromJSON: json)
    }

    func videos(site: TVBoxSite, categoryId: String?, page: Int, keyword: String? = nil) async throws -> [CmsVideo] {
        if let k = keyword, !k.isEmpty {
            let json = try await bridge.searchContent(key: site.key, api: Self.apiFor(site), keyword: k, quick: false)
            return JSSpiderParser.videos(fromJSON: json, siteKey: site.key)
        }
        let json = try await bridge.categoryContent(key: site.key, api: Self.apiFor(site), tid: categoryId ?? "", page: page)
        return JSSpiderParser.videos(fromJSON: json, siteKey: site.key)
    }

    func detail(site: TVBoxSite, id: String) async throws -> CmsVideo {
        let json = try await bridge.detailContent(key: site.key, api: Self.apiFor(site), ids: [id])
        guard let v = JSSpiderParser.detail(fromJSON: json, siteKey: site.key) else { throw CmsError.empty }
        return v
    }

    /// 解析某集的真实播放地址（`playerContent`）。
    func player(site: TVBoxSite, flag: String, id: String) async throws -> (url: String, parse: Int, headers: [String: String]) {
        let json = try await bridge.playerContent(key: site.key, api: Self.apiFor(site), flag: flag, id: id)
        guard let r = JSSpiderParser.player(fromJSON: json) else { throw CmsError.empty }
        return r
    }
}
