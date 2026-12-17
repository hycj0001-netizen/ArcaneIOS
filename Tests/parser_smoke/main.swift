import Foundation

// 纯逻辑冒烟测试：不依赖 UIKit/SwiftUI，可在 Windows（swift-corelibs-foundation）
// 与 macOS 上直接编译运行。由 Tests/run_parser_smoke.ps1 驱动。

var failures = 0

func check(_ cond: Bool, _ name: String) {
    if cond {
        print("PASS  \(name)")
    } else {
        failures += 1
        print("FAIL  \(name)")
    }
}

// 1. TVBox / FongMi 配置 JSON 解析
let json = """
{"spider":"https://x/spider.jar","sites":[{"key":"csp_demo","name":"爬虫源","type":3,"api":"csp_demo","searchable":1},{"key":"cms1","name":"采集源","type":0,"api":"https://example.com/api.php/provide/vod","searchable":1,"hide":0,"style":{"type":"rect","ratio":1.33},"header":{"User-Agent":"CustomUA/1.0","Referer":"https://ref.example/"}},{"key":"hidden","name":"隐藏","type":1,"api":"http://a/b","hide":1},{"key":"objext","name":"扩展","type":0,"api":"http://a/c","ext":{"a":1}}],"lives":[{"name":"央视","url":"http://live.txt","group":"央视"}],"parses":[{"name":"解析","type":1,"url":"http://parse"}],"flags":["qq","youku"]}
"""
do {
    let cfg = try TVBoxConfigParser.parse(text: json)
    check(cfg.sites.count == 4, "解析出 4 个站点")
    check(cfg.sites[0].isSpider && !cfg.sites[0].isCms, "csp_ 识别为爬虫源")
    check(cfg.sites[1].isCms && !cfg.sites[1].isSpider, "HTTP 源识别为采集源")
    check(cfg.sites[1].styleRatio == 1.33 && cfg.sites[1].styleType == "rect", "style 解析")
    check(cfg.sites[2].hide, "hide=1 字段")
    check(cfg.sites[3].ext.contains("\"a\":1"), "对象型 ext 序列化为 JSON 字符串")
    check(cfg.sites[1].headers["User-Agent"] == "CustomUA/1.0" && cfg.sites[1].headers["Referer"] == "https://ref.example/", "站点 header 解析")
    check(cfg.sites[0].headers.isEmpty, "无 header 站点为空字典")
    check(cfg.lives.count == 1 && cfg.lives[0].group == "央视", "lives 解析")
    check(cfg.parses.count == 1 && cfg.parses[0].type == 1, "parses 解析")
    check(cfg.flags == ["qq", "youku"], "flags 解析")
    check(cfg.cmsCount == 2 && cfg.spiderCount == 1, "cms/spider 计数")
} catch {
    failures += 1
    print("FAIL  配置 JSON 解析抛错: \(error)")
}

// 2. base64 包装
let b64 = Data(json.utf8).base64EncodedString()
do {
    let cfg = try TVBoxConfigParser.parse(text: b64)
    check(cfg.sites.count == 4, "base64 包装配置")
} catch {
    failures += 1
    print("FAIL  base64 配置: \(error)")
}

// 3. 非法内容抛错
do {
    _ = try TVBoxConfigParser.parse(text: "not json")
    check(false, "非法 JSON 抛出错误")
} catch {
    check(true, "非法 JSON 抛出错误")
}

// 4. vod_play_url 多线路/多集解析
let (froms, eps) = CmsParser.parsePlay(playFrom: "m3u8$$$mp4", playUrl: "第1集$https://a/1.m3u8#第2集$https://a/2.m3u8$$$https://b/1.mp4")
check(froms == ["m3u8", "mp4"], "线路名解析")
check(eps.count == 2 && eps[0].count == 2 && eps[1].count == 1, "剧集分组")
check(eps[0][0].name == "第1集" && eps[0][0].url == "https://a/1.m3u8", "剧集名与地址")
check(eps[1][0].name == "正片" && eps[1][0].url == "https://b/1.mp4", "无集名的单集")

// 5. 协议相对 URL
let (_, e2) = CmsParser.parsePlay(playFrom: "", playUrl: "//cdn/x.m3u8")
check(e2[0][0].url == "https://cdn/x.m3u8", "协议相对地址补全为 https")

// 6. JSON 影片字段映射
let v = CmsParser.video(from: [
    "vod_id": 101, "vod_name": "测试影片", "vod_pic": "https://img/p.jpg",
    "vod_remarks": "更新至2集", "vod_year": "2026", "vod_area": "大陆",
    "type_name": "剧集", "vod_content": "<p>剧情&nbsp;简介</p>",
    "vod_play_from": "m3u8", "vod_play_url": "第1集$https://a/1.m3u8"
], siteKey: "cms1")
check(v.id == "101" && v.name == "测试影片", "数字 id 转字符串与名称")
check(v.remark == "更新至2集" && v.year == "2026" && v.area == "大陆", "remark/year/area")
check(v.content.contains("剧情 简介"), "HTML 清理")
check(v.episodes.count == 1 && v.episodes[0][0].url == "https://a/1.m3u8", "JSON 剧集")
check(v.siteKey == "cms1", "siteKey 透传")

// 7. XML 采集解析
let xml = """
<?xml version="1.0" encoding="utf-8"?>
<rss version="5.1"><list page="1" pagecount="10">
<class><ty id="1">电影</ty><ty id="2">连续剧</ty></class>
<video><id>7</id><name>XML影片</name><pic>https://img/x.jpg</pic><note>HD</note><year>2025</year><type>动作</type><dl><dd flag="m3u8">第1集$https://a/x1.m3u8#第2集$https://a/x2.m3u8</dd></dl><des><![CDATA[<b>好看的</b>影片]]></des></video>
</list></rss>
"""
do {
    let p = CmsXMLParser(siteKey: "cms1")
    try p.parse(Data(xml.utf8))
    check(p.categories.count == 2 && p.categories[0].name == "电影" && p.categories[1].id == "2", "XML 分类")
    check(p.videos.count == 1 && p.videos[0].name == "XML影片" && p.videos[0].id == "7", "XML 影片基本字段")
    check(p.videos[0].playFrom == ["m3u8"] && p.videos[0].episodes[0].count == 2, "XML 线路与剧集")
    check(p.videos[0].episodes[0][1].url == "https://a/x2.m3u8", "XML 第2集地址")
    check(p.videos[0].content.contains("好看的影片"), "XML CDATA 简介")
    let multi = CmsParser.stripHTML("<p>第一段<br>第二行</p><p>第二段 &amp; 结尾</p>")
    check(multi == "第一段\n第二行\n第二段 & 结尾", "HTML 块级标签转换行并还原实体")
} catch {
    failures += 1
    print("FAIL  XML 解析抛错: \(error)")
}

// 8. URL 拼参：保留原 query，同名参数替换
let u = CmsClient.endpoint("https://example.com/api.php/provide/vod?ac=list&x=1", params: ["ac": "videolist", "wd": "测试 影片"])
let comps = u.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
let items = comps?.queryItems ?? []
check(items.filter { $0.name == "ac" }.count == 1 && items.first(where: { $0.name == "ac" })?.value == "videolist", "ac 参数去重替换")
check(items.first(where: { $0.name == "x" })?.value == "1", "保留原 query 参数")
check(items.first(where: { $0.name == "wd" })?.value == "测试 影片", "关键词编码可还原")

// 9. 直播 TXT（TVBox / DIYP 格式）
let txt = """
央视频道,#genre#
CCTV-1,http://a/1.m3u8
CCTV-2,http://a/2.m3u8#http://b/2.m3u8
# 注释行
卫视频道,#genre#
湖南卫视,http://a/hn.m3u8
"""
let l1 = LiveParser.parse(text: txt)
check(l1.count == 3, "TXT 直播频道数量")
check(l1[0].name == "CCTV-1" && l1[0].group == "央视频道" && l1[0].url == "http://a/1.m3u8", "TXT 频道名/分组/地址")
check(l1[1].url == "http://a/2.m3u8", "多源 TXT 取第一个地址")
check(l1[2].group == "卫视频道", "TXT 分组切换")
check(l1[0].index == 0 && l1[2].index == 2, "index 唯一且连续")

// 10. 直播 M3U
let m3u = """
#EXTM3U
#EXTINF:-1 tvg-logo="http://x/l.png" group-title="央视",CCTV-1 综合
http://a/1.m3u8
#EXTINF:-1 group-title="卫视",湖南卫视
http://a/hn.m3u8
"""
let l2 = LiveParser.parse(text: m3u)
check(l2.count == 2, "M3U 频道数量")
check(l2[0].name == "CCTV-1 综合" && l2[0].group == "央视" && l2[0].logo == "http://x/l.png", "M3U 名称/分组/logo")
check(l2[1].name == "湖南卫视" && l2[1].url == "http://a/hn.m3u8", "M3U 第二频道")

// 11. 去重与空输入
let dup = "组,#genre#\nA,http://a/1\nA,http://a/1\n"
check(LiveParser.parse(text: dup).count == 1, "直播频道去重")
check(LiveParser.parse(text: "   ").isEmpty, "空直播文本返回空数组")

print(failures == 0 ? "\nALL PASS" : "\nFAILURES: \(failures)")
exit(failures == 0 ? 0 : 1)
