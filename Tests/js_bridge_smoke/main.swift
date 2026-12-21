import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// JSBridge 冒烟：对 Tests/mock_js_host.py（模拟 tvbox_js/host.js 的 /rpc 契约）做真实 HTTP 调用。
// 用法：js_bridge_smoke http://127.0.0.1:8766 <token>

var failures = 0

func check(_ cond: Bool, _ name: String) {
    if cond {
        print("PASS  \(name)")
    } else {
        failures += 1
        print("FAIL  \(name)")
    }
}

let base = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "http://127.0.0.1:8766"
let token = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "test-token"

guard let u = URL(string: base) else {
    print("bad base url")
    exit(2)
}
let bridge = JSBridge()
bridge.attach(port: u.port ?? 8766, token: token)

// 与真实 tvbox_js/host.js + worker.js 的契约一致：method 用短名（init/home/category/detail/search/play），
// init 的初始化参数走顶层 extend，args 按 Android NodeHost.javaScriptPacket 的格式组织。
func jsonObject(_ s: String) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
}

do {
    let api = "https://src.example/drpy.js"
    let initRes = try await bridge.initSource(key: "demo", api: api, ext: "{\"k\":1}")
    let initObj = jsonObject(initRes)
    check(initObj["method"] as? String == "init" && initObj["key"] as? String == "demo"
          && initObj["api"] as? String == api && initObj["extend"] as? String == "{\"k\":1}"
          && (initObj["args"] as? [Any])?.isEmpty == true
          && initObj["identity"] as? String == "demo|" + api,
          "init 调用（短名 method、extend 顶层字段、identity）")

    let home = try await bridge.homeVideo(key: "demo", api: api, filter: true)
    let homeObj = jsonObject(home)
    check(homeObj["method"] as? String == "home" && (homeObj["args"] as? [Any])?.first as? Bool == true,
          "home 调用（短名 method、args=[filter]）")

    let cat = try await bridge.categoryContent(key: "demo", api: api, tid: "1", page: 2, filter: false, extend: ["area": "大陆"])
    let catObj = jsonObject(cat)
    let catArgs = catObj["args"] as? [Any] ?? []
    check(catObj["method"] as? String == "category" && catArgs.count == 4
          && catArgs[0] as? String == "1" && catArgs[1] as? String == "2"
          && catArgs[2] as? Bool == false && (catArgs[3] as? [String: String])?["area"] == "大陆",
          "category 调用（短名 method、args=[tid, page, filter, extend]）")

    let search = try await bridge.searchContent(key: "demo", api: api, keyword: "测试", quick: false)
    let searchObj = jsonObject(search)
    let searchArgs = searchObj["args"] as? [Any] ?? []
    check(searchObj["method"] as? String == "search" && searchArgs.count == 3
          && searchArgs[0] as? String == "测试" && searchArgs[1] as? Bool == false && searchArgs[2] as? String == "1",
          "search 调用（短名 method、args=[keyword, quick, page]）")

    let detail = try await bridge.detailContent(key: "demo", api: api, ids: ["123"])
    let detailObj = jsonObject(detail)
    check(detailObj["method"] as? String == "detail" && ((detailObj["args"] as? [Any])?.first as? [String]) == ["123"],
          "detail 调用（短名 method、ids 数组）")

    let play = try await bridge.playerContent(key: "demo", api: api, flag: "m3u8", id: "ep1")
    let playObj = jsonObject(play)
    let playArgs = playObj["args"] as? [Any] ?? []
    check(playObj["method"] as? String == "play" && playArgs.count == 4
          && playArgs[0] as? String == "m3u8" && playArgs[1] as? String == "ep1"
          && (playArgs[2] as? [Any])?.isEmpty == true && (playArgs[3] as? [Any])?.isEmpty == true,
          "play 调用（短名 method、args=[flag, id, [], vipFlags]）")
} catch {
    failures += 1
    print("FAIL  正常调用抛错: \(error)")
}

do {
    _ = try await bridge.homeVideo(key: "bad", api: "https://src.example/drpy.js", filter: false)
    check(false, "爬虫返回 error 时抛错")
} catch let e as JSBridge.BridgeError {
    if case .rpc(let message) = e {
        check(message.contains("boom"), "爬虫错误信息透传")
    } else {
        check(false, "错误类型应为 rpc，实际 \(e)")
    }
} catch {
    check(false, "异常类型不符: \(error)")
}

do {
    let wrong = JSBridge()
    wrong.attach(port: u.port ?? 8766, token: "wrong-token")
    _ = try await wrong.homeVideo(key: "csp_demo", api: "csp_Demo", filter: false)
    check(false, "token 错误应被拒绝")
} catch {
    check("\(error)".contains("403") || "\(error)".contains("token"), "token 错误返回 403")
}

do {
    let detached = JSBridge()
    _ = try await detached.homeVideo(key: "csp_demo", api: "csp_Demo", filter: false)
    check(false, "未 attach 时应抛 notRunning")
} catch JSBridge.BridgeError.notRunning {
    check(true, "未 attach 抛 notRunning")
} catch {
    check(false, "异常类型不符: \(error)")
}

// JSSpiderParser：爬虫返回 JSON → Cms 模型（纯解析逻辑，来自 JSSpiderParser.swift）
let homeJSON = """
{"class":[{"type_id":"1","type_name":"电影"},{"type_id":"2","type_name":"剧集"}],"list":[{"vod_id":101,"vod_name":"爬虫影片","vod_pic":"https://img/p.jpg","vod_remarks":"HD","vod_year":"2026","type_name":"动作","vod_play_from":"m3u8","vod_play_url":"第1集$https://a/1.m3u8#第2集$https://a/2.m3u8"}]}
"""
let cats = JSSpiderParser.categories(fromJSON: homeJSON)
check(cats.count == 2 && cats[0].name == "电影" && cats[1].id == "2", "爬虫分类解析")
let vids = JSSpiderParser.videos(fromJSON: homeJSON, siteKey: "csp_demo")
check(vids.count == 1 && vids[0].name == "爬虫影片" && vids[0].siteKey == "csp_demo", "爬虫影片列表解析")
check(vids.first?.episodes.first?.count == 2, "爬虫剧集解析")
let detailJSON = """
{"list":[{"vod_id":"9","vod_name":"详情片","vod_pic":"","vod_play_from":"m3u8$$$mp4","vod_play_url":"正片$https://a/x.m3u8$$$正片$https://a/y.mp4"}]}
"""
let dv = JSSpiderParser.detail(fromJSON: detailJSON, siteKey: "csp_demo")
check(dv?.name == "详情片" && dv?.playFrom == ["m3u8", "mp4"], "爬虫详情多线路")
check(JSSpiderParser.detail(fromJSON: "{\"list\":[]}", siteKey: "k") == nil, "爬虫详情空返回 nil")
let playJSON = """
{"parse":0,"playUrl":"https://cdn/x.m3u8","header":{"Referer":"https://ref/","User-Agent":"UA"}}
"""
let p = JSSpiderParser.player(fromJSON: playJSON)
check(p?.url == "https://cdn/x.m3u8" && p?.parse == 0 && p?.headers["Referer"] == "https://ref/", "爬虫播放地址解析")
check(JSSpiderParser.player(fromJSON: "{}") == nil, "爬虫播放空返回 nil")
check(JSSpiderParser.categories(fromJSON: "bad json").isEmpty, "爬虫非法 JSON 返回空")

print(failures == 0 ? "\nALL PASS" : "\nFAILURES: \(failures)")
exit(failures == 0 ? 0 : 1)
