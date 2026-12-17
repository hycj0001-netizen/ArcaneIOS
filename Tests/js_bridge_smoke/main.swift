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

do {
    let initRes = try await bridge.initSource(key: "csp_demo", api: "csp_Demo", ext: "")
    check(initRes.contains("init") && initRes.contains("csp_demo"), "init 调用（method 与 key）")
    let home = try await bridge.homeVideo(key: "csp_demo", api: "csp_Demo", filter: true)
    check(home.contains("homeVideo") && home.contains("csp_demo"), "homeVideo 调用（带 key 与 method）")
    let cat = try await bridge.categoryContent(key: "csp_demo", api: "csp_Demo", tid: "1", page: 2)
    check(cat.contains("categoryContent") && cat.contains("1") && cat.contains("2"), "categoryContent 调用（tid 与 page）")
    let search = try await bridge.searchContent(key: "csp_demo", api: "csp_Demo", keyword: "测试", quick: false)
    check(search.contains("searchContent") && search.contains("测试"), "searchContent 调用（关键词）")
    let detail = try await bridge.detailContent(key: "csp_demo", api: "csp_Demo", ids: ["123"])
    check(detail.contains("detailContent") && detail.contains("123"), "detailContent 调用（ids）")
    let play = try await bridge.playerContent(key: "csp_demo", api: "csp_Demo", flag: "m3u8", id: "ep1")
    check(play.contains("playerContent") && play.contains("m3u8") && play.contains("ep1"), "playerContent 调用（flag 与 id）")
} catch {
    failures += 1
    print("FAIL  正常调用抛错: \(error)")
}

do {
    _ = try await bridge.homeVideo(key: "bad", api: "csp_Demo", filter: false)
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

print(failures == 0 ? "\nALL PASS" : "\nFAILURES: \(failures)")
exit(failures == 0 ? 0 : 1)
