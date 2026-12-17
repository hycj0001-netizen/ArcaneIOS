import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// 真实网络冒烟：对 Tests/mock_cms_server.py 起的本地 HTTP 服务调用 CmsClient 的
// categories / videos / search / detail（JSON + XML）以及错误路径。
// 用法：cms_client_smoke <baseURL>   例如 http://127.0.0.1:8765

var failures = 0

func check(_ cond: Bool, _ name: String) {
    if cond {
        print("PASS  \(name)")
    } else {
        failures += 1
        print("FAIL  \(name)")
    }
}

let base = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "http://127.0.0.1:8765"

func makeSite(key: String, api: String) -> TVBoxSite {
    TVBoxSite(
        key: key, name: key, api: api, type: 0, ext: "", jar: "", playUrl: "",
        searchable: true, quickSearch: true, filterable: true, hide: false, isIndex: false,
        styleType: "", styleRatio: 1.0, headers: ["X-Arcane-Test": "1"]
    )
}

let jsonSite = makeSite(key: "json", api: base + "/api")
let xmlSite = makeSite(key: "xml", api: base + "/xml")
let badSite = makeSite(key: "bad", api: base + "/error")

do {
    let cats = try await CmsClient.categories(site: jsonSite)
    check(cats.count == 2 && cats[0].name == "电影" && cats[1].id == "2", "JSON 分类请求与解析")
} catch {
    failures += 1
    print("FAIL  JSON 分类抛错: \(error)")
}

do {
    let page1 = try await CmsClient.videos(site: jsonSite, categoryId: "1", page: 1)
    let page2 = try await CmsClient.videos(site: jsonSite, categoryId: "1", page: 2)
    check(page1.count == 1 && page1[0].name == "电影第1页", "JSON 分类列表第 1 页")
    check(page2.count == 1 && page2[0].id == "102", "JSON 分类列表第 2 页（pg=2）")
    check(page1.first?.episodes.first?.first?.url == "https://cdn.example/1.m3u8", "JSON 列表内剧集解析")
} catch {
    failures += 1
    print("FAIL  JSON 列表抛错: \(error)")
}

do {
    let results = try await CmsClient.search(site: jsonSite, keyword: "测试")
    check(results.count == 1 && results[0].name == "测试搜索结果", "JSON 关键词搜索（wd）")
} catch {
    failures += 1
    print("FAIL  JSON 搜索抛错: \(error)")
}

do {
    let d = try await CmsClient.detail(site: jsonSite, id: "101")
    check(d.name == "详情影片" && d.year == "2026" && d.actor == "演员甲,演员乙", "JSON 详情字段")
    check(d.playFrom == ["线路A", "线路B"] && d.episodes.count == 2, "JSON 详情多线路")
    check(d.episodes[0].count == 2 && d.episodes[1][0].url == "https://cdn.example/b.mp4", "JSON 详情剧集地址")
    check(d.content.contains("详情简介 第一段"), "JSON 详情简介清理")
} catch {
    failures += 1
    print("FAIL  JSON 详情抛错: \(error)")
}

do {
    let cats = try await CmsClient.categories(site: xmlSite)
    check(cats.count == 2 && cats[1].name == "剧集", "XML 分类请求")
    let list = try await CmsClient.videos(site: xmlSite, categoryId: nil, page: 1)
    check(list.count == 1 && list[0].name == "XML影片", "XML 列表请求")
    check(list.first?.episodes.first?.count == 2, "XML 列表内剧集")
    let d = try await CmsClient.detail(site: xmlSite, id: "301")
    check(d.playFrom == ["m3u8"] && d.episodes[0][0].name == "第1集", "XML 详情线路")
} catch {
    failures += 1
    print("FAIL  XML 请求抛错: \(error)")
}

do {
    _ = try await CmsClient.categories(site: badSite)
    check(false, "HTTP 500 抛出 CmsError.http")
} catch let e as CmsError {
    if case .http(let code) = e {
        check(code == 500, "HTTP 500 错误码映射")
    } else {
        check(false, "HTTP 500 应映射为 CmsError.http，实际 \(e)")
    }
} catch {
    check(false, "HTTP 500 异常类型不符: \(error)")
}

do {
    let noData = makeSite(key: "nf", api: base + "/not-exist")
    _ = try await CmsClient.categories(site: noData)
    check(false, "HTTP 404 抛出 CmsError.http")
} catch let e as CmsError {
    if case .http(let code) = e {
        check(code == 404, "HTTP 404 错误码映射")
    } else {
        check(false, "HTTP 404 应映射为 CmsError.http，实际 \(e)")
    }
} catch {
    check(false, "HTTP 404 异常类型不符: \(error)")
}

print(failures == 0 ? "\nALL PASS" : "\nFAILURES: \(failures)")
exit(failures == 0 ? 0 : 1)
