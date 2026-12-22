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

// 12. 搜索语法（SearchQuery.parse）
let q1 = SearchQuery.parse("  三体  ")
check(q1.keyword == "三体" && q1.siteName == nil && !q1.exact, "普通搜索关键词")
let q2 = SearchQuery.parse("@夸克 三体")
check(q2.keyword == "三体" && q2.siteName == "夸克" && !q2.exact, "@源名 指定站源")
let q3 = SearchQuery.parse("!三体")
check(q3.keyword == "三体" && q3.exact && q3.siteName == nil, "! 精确搜索")
let q4 = SearchQuery.parse("@夸克 !三体")
check(q4.keyword == "三体" && q4.siteName == "夸克" && q4.exact, "@源名 + 精确搜索组合")
let q5 = SearchQuery.parse("@没有空格的源名")
check(q5.siteName == nil && q5.keyword == "@没有空格的源名", "无空格时 @ 不当作站源前缀")

// 13. 集名工具（EpisodeNameTools）
check(EpisodeNameTools.simplified("第1集 [HD]") == "第1集", "精简集名去掉方括号")
check(EpisodeNameTools.simplified("【完结】第2集") == "第2集", "精简集名去掉中文方头括号")
check(EpisodeNameTools.simplified("第3集（高清）") == "第3集", "精简集名去掉圆括号")
check(EpisodeNameTools.number(from: "第12集") == 12, "解析「第12集」")
check(EpisodeNameTools.number(from: "EP07") == 7, "解析「EP07」")
check(EpisodeNameTools.number(from: "S01E05") == 5, "解析「S01E05」")
check(EpisodeNameTools.number(from: "08") == 8, "解析纯数字集名")
check(EpisodeNameTools.number(from: "正片") == nil, "无集号返回 nil")
let eps3 = [CmsEpisode(name: "第1集", url: "u1"), CmsEpisode(name: "第2集", url: "u2"), CmsEpisode(name: "第3集", url: "u3")]
check(EpisodeNameTools.index(ofEpisode: 2, in: eps3) == 1, "按集号找下标")
check(EpisodeNameTools.ordered(eps3, order: .descending).first?.name == "第3集", "倒序排列")
check(EpisodeNameTools.ordered(eps3, order: .ascending).first?.name == "第1集", "正序排列")
check(EpisodeRange.clamp(0, in: eps3) == 1 && EpisodeRange.clamp(99, in: eps3) == 3, "跳转集号钳制到范围")
check(EpisodeRange.clamp(1, in: []) == nil, "空剧集返回 nil")

// 14. 线路徽章（LineBadge）
check(LineBadge.badge(for: "蓝光1080P") == "蓝光", "蓝光线路徽章")
check(LineBadge.badge(for: "4K HDR") == "4K", "4K 线路徽章")
check(LineBadge.badge(for: "m3u8") == "HLS", "m3u8 徽章")
check(LineBadge.badge(for: "普通线路") == nil, "普通线路无徽章")

// 15. 观看统计（WatchStats）
let cal = Calendar(identifier: .gregorian)
let now = Date(timeIntervalSince1970: 1_800_000_000)
func mkHistory(_ name: String, _ typeName: String, daysAgo: Int, eps: Int = 1) -> WatchHistoryItem {
    let d = cal.date(byAdding: .day, value: -daysAgo, to: now) ?? now
    let episodes = (0..<eps).map { CmsEpisode(name: "第\($0 + 1)集", url: "u\($0)") }
    let v = CmsVideo(id: name, name: name, pic: "", remark: "", year: "", typeName: typeName, area: "", lang: "", actor: "", director: "", content: "", playFrom: [], episodes: [episodes], siteKey: "s")
    return WatchHistoryItem(video: v, episode: episodes.first ?? CmsEpisode(name: "正片", url: "u"), watchedAt: d)
}
let hist = [
    mkHistory("片A", "电影", daysAgo: 0),
    mkHistory("片A", "电影", daysAgo: 0),
    mkHistory("片B", "连续剧", daysAgo: 2, eps: 3),
    mkHistory("片C", "动作", daysAgo: 10),
]
let st = WatchStats.compute(from: hist, now: now, calendar: cal)
check(st.totalCount == 4, "统计总数")
check(st.todayCount == 2, "今日观看")
check(st.weekCount == 3, "最近 7 天观看")
check(st.movieCount == 3 && st.seriesCount == 1, "电影/剧集划分")
check(st.topShows.first?.name == "片A" && st.topShows.first?.count == 2, "刷剧 TOP3 首位")
check(st.genreDistribution.first?.name == "电影", "类型分布首位")
check(WatchStats.compute(from: [], now: now).totalCount == 0, "空历史统计为 0")
let week = WatchStats.last7Days(from: hist, now: now, calendar: cal)
check(week.count == 7 && week.last?.count == 2, "最近 7 天柱状数据")

// 16. 备份导出/导入（ArcaneBackup）
var backup = ArcaneBackup()
backup.subscriptions = [Subscription(name: "测试", url: "http://example.com/sub.json")]
backup.history = hist
backup.favorites = [hist[0].video]
if let json = backup.exportJSON(), let parsed = ArcaneBackup.importJSON(json) {
    check(parsed.subscriptions.count == 1 && parsed.subscriptions[0].name == "测试", "备份订阅往返")
    check(parsed.history.count == 4 && parsed.favorites.count == 1, "备份历史/收藏往返")
} else {
    check(false, "备份 JSON 往返失败")
}
check(ArcaneBackup.importJSON("not json") == nil, "非法备份 JSON 返回 nil")

// 17. 主题（ArcaneTheme / ThemeUtil）
check(ArcaneTheme.from("light") == .light && ArcaneTheme.from("unknown") == .obsidian, "主题解析与回退")
check(ArcaneTheme.obsidian.isLight == false && ArcaneTheme.light.isLight && ArcaneTheme.iceWhite.isLight && ArcaneTheme.vivid.isLight == false, "明暗主题判定")
check(ArcaneTheme.allCases.count == 4, "四个主题")
check(ArcaneTheme.obsidian.accentARGB == 0xFF4ACF8C && ArcaneTheme.obsidian.backgroundARGB == 0xFF12141A, "主题 ARGB 值")

// 18. 徽章（BadgeStore）
let matched = BadgeStore.match(text: "流浪地球2 4K HDR 完结", in: BadgeStore.builtin, max: 2)
check(matched.count == 2 && matched[0].label == "4K" && matched[1].label == "HDR", "徽章匹配取前 2 个")
check(BadgeStore.match(text: "普通影片", in: BadgeStore.builtin).isEmpty, "普通影片无徽章")
check(BadgeStore.builtin.count == 7, "内置 7 个徽章")
let custom = MediaBadge(id: "custom-x", label: "X", keywords: ["独家"], colorHex: "123456")
let added = BadgeStore.adding(custom, to: BadgeStore.builtin)
check(added.count == 8 && added.last?.id == "custom-x", "添加自定义徽章")
let replaced = BadgeStore.adding(MediaBadge(id: "custom-x", label: "Y", keywords: ["独家"], colorHex: "654321"), to: added)
check(replaced.count == 8 && replaced.last?.label == "Y", "同 id 徽章覆盖")
check(BadgeStore.removing(id: "custom-x", from: added).count == 7, "移除徽章")
check(MediaBadge(id: "x", label: "x", keywords: [], colorHex: "E53935").color.red == 0xE5 / 255.0, "徽章颜色解析")

// 19. 下载任务进度（DownloadTaskItem）
check(DownloadTaskItem.progress(downloaded: 50, total: 100) == 0.5, "下载进度 50%")
check(DownloadTaskItem.progress(downloaded: 200, total: 100) == 1.0, "下载进度不超过 100%")
check(DownloadTaskItem.progress(downloaded: 0, total: 0) == 0, "未知大小进度为 0")
check(DownloadTaskItem.progress(downloaded: 10, total: 0) == 0, "总大小未知时不计算")
check(DownloadTaskItem.progress(downloaded: -5, total: 100) == 0, "负进度为 0")

// 20. EPG 节目单（EpgParser / XMLTV）
let xmltv = """
<?xml version="1.0" encoding="UTF-8"?>
<tv>
<channel id="cctv1"><display-name>央视一套</display-name></channel>
<channel id="hnws"><display-name>湖南卫视</display-name></channel>
<programme channel="cctv1" start="20261217180000 +0800" stop="20261217190000 +0800"><title>新闻联播</title></programme>
<programme channel="cctv1" start="20261217190000 +0800" stop="20261217200000 +0800"><title>焦点访谈 &amp; 评论</title></programme>
<programme channel="hnws" start="20261217193000 +0800" stop="20261217210000 +0800"><title>快乐大本营</title></programme>
</tv>
"""
let epg = EpgParser.parse(xmltv: xmltv)
check(epg.count == 2, "EPG 解析出 2 个频道")
check(epg["央视一套"]?.count == 2, "央视一套 2 个节目")
check(epg["央视一套"]?.first?.title == "新闻联播", "节目标题解析")
check(epg["央视一套"]?.last?.title == "焦点访谈 & 评论", "XML 实体解码")
check(epg["央视一套"]?.first?.start == EpgParser.parseDate("20261217180000 +0800"), "节目开始时间")
let nowInNews = EpgParser.parseDate("20261217183000 +0800")!
let nowInFocus = EpgParser.parseDate("20261217191500 +0800")!
let nowLate = EpgParser.parseDate("20261217220000 +0800")!
check(EpgParser.currentProgram(channelName: "央视一套", from: epg, at: nowInNews)?.title == "新闻联播", "当前节目：新闻联播")
check(EpgParser.currentProgram(channelName: "央视一套", from: epg, at: nowInFocus)?.title == "焦点访谈 & 评论", "当前节目：焦点访谈")
check(EpgParser.currentProgram(channelName: "央视一套", from: epg, at: nowLate) == nil, "无当前节目返回 nil")
check(EpgParser.currentProgram(channelName: "CCTV1", from: epg, at: nowInNews) == nil, "频道名不匹配返回 nil")
check(EpgParser.matchChannel(channelName: "央视一套", in: epg) == "央视一套", "频道名精确匹配")
check(EpgParser.parseDate("bad") == nil, "非法日期返回 nil")
check(EpgParser.formatTime(nowInNews).hasSuffix(":30"), "时间格式化 HH:mm")
check(EpgParser.formatTime(nowInNews).count == 5, "时间格式长度为 5")

// 21. 轨道工具（TrackTools）
check(TrackTools.audioName(name: "", language: "中文", index: 0) == "中文", "音轨名回退语言")
check(TrackTools.audioName(name: "", language: "", index: 2) == "音轨 3", "音轨名回退序号")
check(TrackTools.audioName(name: "国语", language: "zh", index: 0) == "国语", "音轨名优先")
check(TrackTools.subtitleName(name: "", language: "英文", index: 1) == "英文", "字幕名回退语言")
check(TrackTools.subtitleName(name: "", language: "", index: 0) == "字幕 1", "字幕名回退序号")
check(TrackTools.isSelected(selectedIndex: 1, index: 1) && !TrackTools.isSelected(selectedIndex: 1, index: 0), "轨道选中状态")
check(TrackTools.isSelected(selectedIndex: -1, index: 0) == false, "无选中")
check(TrackTools.nextSelectedIndex(current: 0, candidate: 2, count: 3) == 2, "切换轨道索引")
check(TrackTools.nextSelectedIndex(current: 0, candidate: 3, count: 3) == nil, "越界轨道索引返回 nil")
check(TrackTools.languageDisplay("zh-Hans") == "中文" && TrackTools.languageDisplay("eng") == "英文" && TrackTools.languageDisplay("jpn") == "日文", "语言码中文显示")
check(TrackTools.languageDisplay("xx") == "xx", "未知语言码原样返回")

// 22. 直播订阅校验（LiveSubscriptionStore）
check(LiveSubscriptionStore.validate(url: "https://example.com/live.m3u"), "校验 HTTPS 直播地址")
check(LiveSubscriptionStore.validate(url: "http://a/b.txt"), "校验 HTTP 直播地址")
check(!LiveSubscriptionStore.validate(url: ""), "空直播地址无效")
check(!LiveSubscriptionStore.validate(url: "not a url"), "非法文本无效")
check(LiveSubscriptionStore.validate(url: "#EXTM3U\n#EXTINF:-1,频道\nhttp://a/1.m3u8"), "校验 M3U 文本")
check(LiveSubscriptionStore.validate(url: "央视频道,#genre#\nCCTV-1,http://a/1"), "校验 TXT 文本")

// 23. 追剧（TrackingTools）
func mkVideo(_ name: String, remark: String, episodes: Int, typeName: String = "连续剧") -> CmsVideo {
    let eps = (0..<episodes).map { CmsEpisode(name: "第\($0 + 1)集", url: "https://a/\($0).m3u8") }
    return CmsVideo(id: name, name: name, pic: "", remark: remark, year: "", typeName: typeName, area: "", lang: "", actor: "", director: "", content: "", playFrom: ["m3u8"], episodes: [eps], siteKey: "cms1")
}
let tv = mkVideo("示例剧", remark: "更新至10集", episodes: 10)
check(TrackingTools.isSeries(tv) == true, "多集影片是剧集")
check(TrackingTools.isSeries(mkVideo("电影", remark: "HD", episodes: 1, typeName: "电影")) == false, "单集电影不是剧集")
check(TrackingTools.episodeCount(tv) == 10, "当前主线路集数")
let entry = TrackingTools.makeEntry(video: tv)
check(entry.hasUpdate == false && entry.lastEpisodeCount == 10, "新建追剧条目")
let more = TrackingTools.refreshed(entry: entry, latest: mkVideo("示例剧", remark: "更新至12集", episodes: 12))
check(more.hasUpdate && more.latestEpisodeCount == 12 && more.lastEpisodeCount == 10, "集数增加检测为有更新")
check(TrackingTools.updateSummary(more) == "更新 +2 集（共 12 集）", "更新提示文案（集数）")
let same = TrackingTools.refreshed(entry: entry, latest: tv)
check(same.hasUpdate == false, "无变化不标记更新")
let remarkOnly = TrackingTools.refreshed(entry: entry, latest: mkVideo("示例剧", remark: "更新至10集 抢先看", episodes: 10))
check(remarkOnly.hasUpdate && TrackingTools.updateSummary(remarkOnly).contains("有更新"), "备注变化检测为有更新")
let acked = TrackingTools.acknowledged(more)
check(acked.hasUpdate == false && acked.lastEpisodeCount == 12, "确认已看后清除更新并更新基准")
check(TrackingTools.updateSummary(entry) == "更新至10集", "无更新显示备注")

// 24. 播放增强（PlaybackTools）
check(PlaybackTools.nextEpisodeIndex(current: 0, count: 3) == 1, "下一集下标")
check(PlaybackTools.nextEpisodeIndex(current: 2, count: 3) == nil, "最后一集无下一集")
check(PlaybackTools.nextEpisodeIndex(current: -1, count: 3) == nil, "非法当前下标返回 nil")
check(PlaybackTools.shouldSkipIntro(current: 10, introSeconds: 90, alreadySkipped: false), "片头区间内跳过")
check(!PlaybackTools.shouldSkipIntro(current: 100, introSeconds: 90, alreadySkipped: false), "超过片头不跳过")
check(!PlaybackTools.shouldSkipIntro(current: 10, introSeconds: 90, alreadySkipped: true), "已跳过不重复")
check(!PlaybackTools.shouldSkipIntro(current: 10, introSeconds: 0, alreadySkipped: false), "未设置片头不跳过")
check(PlaybackTools.shouldSkipOutro(current: 1450, duration: 1500, outroSeconds: 60, alreadySkipped: false), "片尾区间内跳过")
check(!PlaybackTools.shouldSkipOutro(current: 1400, duration: 1500, outroSeconds: 60, alreadySkipped: false), "未到片尾不跳过")
check(!PlaybackTools.shouldSkipOutro(current: 1450, duration: 1500, outroSeconds: 0, alreadySkipped: false), "未设置片尾不跳过")
check(!PlaybackTools.shouldSkipOutro(current: 50, duration: 60, outroSeconds: 60, alreadySkipped: false), "片尾秒数过大不生效")
check(PlaybackTools.resumePosition(saved: 120, duration: 1500) == 120, "有效续播进度")
check(PlaybackTools.resumePosition(saved: 1498, duration: 1500) == nil, "接近片尾不续播")
check(PlaybackTools.resumePosition(saved: 2, duration: 1500) == nil, "过小进度不续播")
check(PlaybackTools.formatDuration(125) == "02:05" && PlaybackTools.formatDuration(3725) == "1:02:05", "时长格式化")
check(AspectMode.from("fill") == .fill && AspectMode.from("bogus") == .fit && AspectMode.allCases.count == 3, "画面比例解析")

// 25. 弹幕解析（DanmakuParser）
let dmXML = """
<?xml version="1.0" encoding="UTF-8"?><i>
<d p="12.5,1,25,16777215,1700000000,0,abc,1">前方高能</d>
<d p="3.2,5,18,16711680,1700000001,0,def,2">顶部弹幕 &amp; 测试</d>
<d p="20,4,25,255,1700000002,0,ghi,3">底部弹幕</d>
<d p="bad">忽略</d>
</i>
"""
let dm = DanmakuParser.parse(dmXML)
check(dm.count == 3, "XML 弹幕条数（忽略非法条目）")
check(dm[0].time == 3.2 && dm[0].mode == 5 && dm[0].text == "顶部弹幕 & 测试", "XML 弹幕按时间排序与实体解码")
check(dm[1].time == 12.5 && dm[1].color == 16777215 && dm[1].mode == 1 && dm[1].fontSize == 25, "XML 弹幕字段解析")
check(dm[2].color == 255 && dm[2].isBottom && dm[2].text == "底部弹幕", "底部弹幕与颜色")
check(DanmakuParser.active(dm, at: 5.0).count == 1, "当前时刻活动弹幕数量")
check(DanmakuParser.active(dm, at: 13.0).contains { $0.text == "前方高能" }, "滚动弹幕存活窗口内显示")
check(!DanmakuParser.active(dm, at: 25.0).contains { $0.text == "前方高能" }, "超出存活窗口不显示")
check(DanmakuParser.progress(dm[1], at: 16.5, window: 8.0) == 0.5, "弹幕进度 50%")
let dmJSON = """
[{"time":1,"mode":1,"color":"#00FF00","text":"JSON弹幕"},{"time":2,"text":"默认颜色"}]
"""
let dj = DanmakuParser.parseJSON(dmJSON)
check(dj.count == 2 && dj[0].color == 0x00FF00 && dj[0].text == "JSON弹幕", "JSON 弹幕解析与十六进制颜色")
check(dj[1].color == 0xFFFFFF && dj[1].mode == 1, "JSON 弹幕默认颜色与模式")
check(DanmakuParser.parse("  " + dmJSON + "  ").count == 2, "自动识别 JSON 格式")
check(DanmakuParser.parse("no danmaku").isEmpty, "非法弹幕文本返回空")

// 26. 观看历史工具（HistoryTools）
let h1 = WatchHistoryItem(video: mkVideo("片一", remark: "", episodes: 1, typeName: "电影"), episode: CmsEpisode(name: "正片", url: "u1"), watchedAt: now)
let h2 = WatchHistoryItem(video: mkVideo("片二", remark: "", episodes: 1, typeName: "电影"), episode: CmsEpisode(name: "正片", url: "u2"), watchedAt: now.addingTimeInterval(-60))
let h3 = WatchHistoryItem(video: mkVideo("片三", remark: "", episodes: 1, typeName: "电影"), episode: CmsEpisode(name: "正片", url: "u3"), watchedAt: now.addingTimeInterval(-120))
let hist3 = [h1, h2, h3]
check(HistoryTools.truncate(hist3, limit: 2).map { $0.id } == ["u1", "u2"], "历史截断到上限")
check(HistoryTools.truncate(hist3, limit: 0) == hist3 && HistoryTools.truncate(hist3, limit: 10) == hist3, "上限非法或足够大时不截断")
check(HistoryTools.isFavorited(h1, favorites: [h1.video]), "收藏影片识别")
check(!HistoryTools.isFavorited(h2, favorites: [h1.video]), "未收藏影片识别")
let kept = HistoryTools.removingUnfavorited(hist3, favorites: [h1.video, h3.video])
check(kept.map { $0.id } == ["u1", "u3"], "清空未收藏历史只保留收藏影片")
check(HistoryTools.removingUnfavorited(hist3, favorites: []).isEmpty, "无收藏时全部清空")

// 27. 在线弹幕 API 工具（DanmakuTools）
check(DanmakuTools.episodeNumber(from: "第12集") == 12 && DanmakuTools.episodeNumber(from: "正片") == 1, "集名解析集号（回退第 1 集）")
if let u = DanmakuTools.apiURL(template: "https://host/api?name={name}&episode={episode}", name: "三体 第一季", episode: "第5集") {
    let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
    check(items.first(where: { $0.name == "name" })?.value == "三体 第一季", "模板 {name} 占位符与 URL 编码")
    check(items.first(where: { $0.name == "episode" })?.value == "5", "模板 {episode} 占位符")
    check(u.host == "host" && u.path == "/api", "模板地址结构保留")
} else {
    check(false, "模板地址生成失败")
}
if let u2 = DanmakuTools.apiURL(template: "https://host/api?name={name}&episode={episode}", name: "A&B", episode: "EP03") {
    let items = URLComponents(url: u2, resolvingAgainstBaseURL: false)?.queryItems ?? []
    check(items.first(where: { $0.name == "name" })?.value == "A&B", "片名中的 & 被正确编码")
    check(items.first(where: { $0.name == "episode" })?.value == "3", "EP03 解析为第 3 集")
} else {
    check(false, "含 & 片名模板地址生成失败")
}
check(DanmakuTools.apiURL(template: "   ", name: "x", episode: "第1集") == nil, "空模板返回 nil")
check(DanmakuTools.apiURL(template: "ftp://host/api?name={name}", name: "x", episode: "第1集") == nil, "非 HTTP(S) 模板返回 nil")
check(DanmakuTools.apiURL(template: "not a url", name: "x", episode: "第1集") == nil, "非法模板返回 nil")

// 28. 追剧日历（TrackingCalendarTools）
let tA = TrackingTools.makeEntry(video: mkVideo("剧A", remark: "更新至3集", episodes: 3), now: now)
let tB = TrackingTools.makeEntry(video: mkVideo("剧B", remark: "更新至5集", episodes: 5), now: now.addingTimeInterval(-86400 * 2))
let tC = TrackingTools.refreshed(entry: tA, latest: mkVideo("剧A", remark: "更新至4集", episodes: 4), now: now)
let grouped = TrackingCalendarTools.groupByDay([tA, tB, tC], newestFirst: true, calendar: cal)
check(grouped.count == 2, "追剧按日期分组")
check(grouped.first?.entries.count == 2, "同一天条目合并")
check(grouped.first!.day > grouped.last!.day, "最近优先排序")
let oldest = TrackingCalendarTools.groupByDay([tA, tB, tC], newestFirst: false, calendar: cal)
check(oldest.first!.day < oldest.last!.day, "最早优先排序")
check(TrackingCalendarTools.updatedOnly([tA, tC]).map { $0.video.name } == ["剧A"], "只看有更新的追剧")
check(TrackingCalendarTools.dayTitle(cal.startOfDay(for: now), now: now, calendar: cal) == "今天", "日期标题：今天")
check(TrackingCalendarTools.dayTitle(cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!, now: now, calendar: cal) == "昨天", "日期标题：昨天")
check(TrackingCalendarTools.groupByDay([], newestFirst: true, calendar: cal).isEmpty, "空追剧分组为空")

// 29. 观看时长（WatchDurationTools）
let dVidA = mkVideo("时长片A", remark: "", episodes: 1, typeName: "电影")
let dVidB = mkVideo("时长片B", remark: "", episodes: 1, typeName: "电影")
var recs: [String: WatchDurationRecord] = [:]
recs = WatchDurationTools.adding(seconds: 30, video: dVidA, to: recs)
recs = WatchDurationTools.adding(seconds: 45, video: dVidA, to: recs)
recs = WatchDurationTools.adding(seconds: 100, video: dVidB, to: recs)
check(recs.count == 2, "时长记录按影片聚合")
check(recs[dVidA.siteKey + "|" + dVidA.id]?.seconds == 75, "同影片时长累加")
check(WatchDurationTools.totalSeconds(recs) == 175, "总观看秒数")
check(WatchDurationTools.topShows(recs, limit: 1).first?.name == "时长片B", "时长排行首位")
check(WatchDurationTools.adding(seconds: 0, video: dVidA, to: recs) == recs, "0 秒不记录")
check(WatchDurationTools.formatHours(0) == "0 分钟" && WatchDurationTools.formatHours(45) == "45 秒" && WatchDurationTools.formatHours(125) == "2 分钟" && WatchDurationTools.formatHours(5400) == "1.50 小时", "时长格式化")

// 30. 缓存工具（CacheTools）
let fmTmp = FileManager.default
let cacheDir = fmTmp.temporaryDirectory.appendingPathComponent("arcane-cache-test-\(UUID().uuidString)", isDirectory: true)
try? fmTmp.createDirectory(at: cacheDir, withIntermediateDirectories: true)
try? Data(repeating: 1, count: 100).write(to: cacheDir.appendingPathComponent("a.bin"))
try? Data(repeating: 2, count: 250).write(to: cacheDir.appendingPathComponent("b.bin"))
check(CacheTools.directorySize(cacheDir) == 350, "目录占用统计")
check(CacheTools.directorySize(cacheDir.appendingPathComponent("missing")) == 0, "不存在目录返回 0")
try? fmTmp.removeItem(at: cacheDir)
check(CacheTools.directorySize(cacheDir) == 0, "删除后目录占用为 0")
check(CacheTools.formatBytes(0) == "0 B" && CacheTools.formatBytes(512) == "512 B", "字节格式化（B）")
check(CacheTools.formatBytes(2048) == "2.0 KB" && CacheTools.formatBytes(5 * 1024 * 1024) == "5.00 MB", "字节格式化（KB/MB）")
check(CacheTools.formatBytes(2 * 1024 * 1024 * 1024) == "2.00 GB", "字节格式化（GB）")

// 31. 首页推荐排序（HomeRecommendTools）
func mkRec(_ name: String, remark: String, year: String) -> CmsVideo {
    CmsVideo(id: name, name: name, pic: "", remark: remark, year: year, typeName: "", area: "", lang: "", actor: "", director: "", content: "", playFrom: [], episodes: [], siteKey: "s")
}
let rA = mkRec("Bravo", remark: "更新至5集", year: "2024")
let rB = mkRec("alpha", remark: "全30集", year: "2020")
let rC = mkRec("Charlie", remark: "", year: "2026")
let rv = [rA, rB, rC]
check(HomeRecommendTools.sort(rv, by: .source).map { $0.name } == ["Bravo", "alpha", "Charlie"], "默认顺序不变")
check(HomeRecommendTools.sort(rv, by: .nameAsc).map { $0.name } == ["alpha", "Bravo", "Charlie"], "按名称排序")
check(HomeRecommendTools.sort(rv, by: .yearDesc).map { $0.year } == ["2026", "2024", "2020"], "按年份新到旧")
check(HomeRecommendTools.sort(rv, by: .remark).map { $0.name } == ["alpha", "Bravo", "Charlie"], "更新优先排序")
check(HomeRecommendTools.remarkRank("更新至12集") == 12 && HomeRecommendTools.remarkRank("全集") == 100000 && HomeRecommendTools.remarkRank("") == 0, "备注权重")
check(HomeRecommendTools.filter(rv, keyword: "br").map { $0.name } == ["Bravo"], "名称关键字过滤")
check(HomeRecommendTools.filter(rv, keyword: " ").count == 3, "空关键字返回全部")
check(HomeSortOrder.from("bogus") == .source && HomeSortOrder.allCases.count == 4, "排序枚举解析")

// 32. 运行日志（LogTools）
let logDate = Date(timeIntervalSince1970: 1_800_000_000)
var logList: [LogEntry] = []
logList = LogTools.adding(LogEntry(date: logDate, level: "INFO", message: "第一条"), to: logList)
logList = LogTools.adding(LogEntry(date: logDate, level: "ERROR", message: "第二条"), to: logList)
check(logList.count == 2 && logList.first?.message == "第二条" && logList.last?.message == "第一条", "日志追加到最前")
var bigLogs: [LogEntry] = []
for i in 0..<10 { bigLogs = LogTools.adding(LogEntry(date: logDate, level: "INFO", message: "m\(i)"), to: bigLogs, limit: 5) }
check(bigLogs.count == 5 && bigLogs.first?.message == "m9" && bigLogs.last?.message == "m5", "日志按上限截断保留最新")
let exported = LogTools.exportText(logList)
check(exported.contains("[ERROR] 第二条") && exported.contains("[INFO] 第一条"), "日志导出文本包含级别与内容")
check(exported.split(separator: "\n").count == 2, "日志导出每行一条")
check(LogTools.trim(logList, limit: 0) == logList, "上限非法不截断")
check(LogTools.exportText([]).isEmpty, "空日志导出为空字符串")

// 33. 网页主页地址（WebHomeTools）
check(WebHomeTools.normalize("example.com")?.absoluteString == "https://example.com", "裸域名自动补 https://")
check(WebHomeTools.normalize("  https://a.b/c?d=1  ")?.absoluteString == "https://a.b/c?d=1", "HTTPS 地址原样保留")
check(WebHomeTools.normalize("http://localhost:8080/home")?.absoluteString == "http://localhost:8080/home", "HTTP 地址保留")
check(WebHomeTools.normalize("file:///tmp/home.html")?.scheme == "file", "file 地址保留")
check(WebHomeTools.normalize("") == nil && WebHomeTools.normalize("   ") == nil, "空地址返回 nil")
check(WebHomeTools.normalize("not a url") == nil, "非法地址返回 nil")
check(WebHomeTools.isLoadable(URL(string: "https://a.com")!) && WebHomeTools.isLoadable(URL(string: "file:///x")!) && !WebHomeTools.isLoadable(URL(string: "ftp://a.com")!), "可加载协议判定")

// 34. 线路探测（LineProbe）
check(LineProbe.quality("4K HDR") == 100 && LineProbe.quality("m3u8") == 60 && LineProbe.quality("普通") == 30, "线路质量评分")
check(LineProbe.label("蓝光1080P") == "蓝光" && LineProbe.label("普通") == "", "线路探测标签")
let lines = ["普通线路", "4K 超清", "m3u8", "蓝光"]
check(LineProbe.sortedLines(lines).first == "4K 超清", "线路按质量降序")
check(LineProbe.sortedLines(lines).last == "普通线路", "质量最低的排最后")
check(LineProbe.sortedLines(lines).count == lines.count, "线路排序不丢项")

// 35. 更新日志与应用自定义
check(ChangelogStore.entries.count >= 1 && ChangelogStore.entries.first?.version == "1.0.60beta107", "更新日志条目")
check(ChangelogStore.hasNewVersion(current: "1.0.60beta107") == true, "预览页显示新版本说明")
check(AppCustomStore.displayName == "Arcane", "默认应用名")

// 36. 媒体库/海报（MediaLibraryTools / PosterStyle）
let favV = mkVideo("收藏片", remark: "", episodes: 1)
let histV = mkVideo("历史片", remark: "", episodes: 1)
let histFav = WatchHistoryItem(video: favV, episode: CmsEpisode(name: "正片", url: "u0"), watchedAt: now)
let merged = MediaLibraryTools.merge(favorites: [favV], history: [histFav, WatchHistoryItem(video: histV, episode: CmsEpisode(name: "正片", url: "u1"), watchedAt: now)])
check(merged.count == 2 && merged.first?.name == "收藏片", "媒体库合并去重（收藏在前）")
let yV1 = mkVideo("片甲", remark: "", episodes: 1); let yV2 = mkVideo("片乙", remark: "", episodes: 1)
check(MediaLibraryTools.group([yV1, yV2], by: .year).count >= 1, "媒体库按年份分组")
check(MediaLibraryTools.caption("这是一个非常非常长的影片标题") == "这是一个非常非常长的影…", "海报标题截断")
check(MediaLibraryTools.caption("短片名") == "短片名", "短标题不截断")
check(PosterStyle.from("petal") == .petal && PosterStyle.from("bogus") == .rounded && PosterStyle.allCases.count == 3, "海报样式解析")
check(PosterStyle.petal.cornerRadius == 20 && PosterStyle.rectangle.cornerRadius == 2, "海报圆角值")
check(MediaLibraryGroup.allCases.count == 3, "媒体库分组方式")

// 37. 纯滑动选集（PureSwipeTools）
let swipeEps = [CmsEpisode(name: "第1集", url: "u1"), CmsEpisode(name: "第2集", url: "u2"), CmsEpisode(name: "第3集", url: "u3")]
check(PureSwipeTools.episode(at: 1, in: swipeEps)?.name == "第2集", "按 page 取剧集")
check(PureSwipeTools.episode(at: -1, in: swipeEps) == nil && PureSwipeTools.episode(at: 3, in: swipeEps) == nil, "越界 page 返回 nil")
check(PureSwipeTools.page(for: swipeEps[2], in: swipeEps) == 2, "按剧集找 page")
check(PureSwipeTools.page(for: CmsEpisode(name: "不存在", url: "x"), in: swipeEps) == 0, "找不到剧集返回 0")
check(PureSwipeTools.shouldSwitch(enabled: true, page: 1, currentPage: 0, episodeCount: 3), "开启且有效切集")
check(!PureSwipeTools.shouldSwitch(enabled: false, page: 1, currentPage: 0, episodeCount: 3), "未开启不切集")
check(!PureSwipeTools.shouldSwitch(enabled: true, page: 0, currentPage: 0, episodeCount: 3), "相同 page 不切")
check(!PureSwipeTools.shouldSwitch(enabled: true, page: 3, currentPage: 0, episodeCount: 3), "越界不切")
check(!PureSwipeTools.shouldSwitch(enabled: true, page: 0, currentPage: 0, episodeCount: 1), "单集不切")

// 38. 外挂字幕解析（SubtitleParser）
let srt = """
1
00:00:01,000 --> 00:00:03,000
第一句字幕

2
00:00:04,500 --> 00:00:06,000
第二句字幕
"""
let srtCues = SubtitleParser.parse(srt)
check(srtCues.count == 2, "SRT 解析条数")
check(srtCues.first?.start == 1.0 && srtCues.first?.end == 3.0 && srtCues.first?.text == "第一句字幕", "SRT 时间/文本")
check(srtCues.last?.start == 4.5, "SRT 毫秒精度")
let vtt = """
WEBVTT

00:00:01.000 --> 00:00:02.000 align:start
<c.yellow>VTT 字幕</c>
"""
let vttCues = SubtitleParser.parse(vtt)
check(vttCues.count == 1 && vttCues.first?.text == "VTT 字幕", "VTT 解析与标签去除")
let ass = """
[Script Info]
ScriptType: v4.00+

[Events]
Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,ASS\\N字幕{\\i1}斜体
Dialogue: 0,0:00:05.00,0:00:07.00,Default,,0,0,0,,第二句
"""
let assCues = SubtitleParser.parse(ass)
check(assCues.count == 2, "ASS 解析条数")
check(assCues.first?.text == "ASS\n字幕斜体", "ASS 样式代码去除与 \\N 换行")
check(assCues.first?.start == 1.0 && assCues.last?.end == 7.0, "ASS 时间")
check(SubtitleParser.parse(srt) == SubtitleParser.parseSRT(srt), "自动识别 SRT")
check(SubtitleParser.active(srtCues, at: 2.0).count == 1 && SubtitleParser.active(srtCues, at: 2.0).first?.text == "第一句字幕", "当前时间字幕")
check(SubtitleParser.active(srtCues, at: 3.5).isEmpty, "字幕间隔无显示")
check(SubtitleParser.parseTime("01:02:03,500", comma: true) == 3723.5, "时间戳解析")
check(SubtitleParser.parseTime("bad", comma: false) == nil, "非法时间戳返回 nil")

// 39. 投屏（CastingTools）
check(CastingTools.canCast(url: "https://a/1.m3u8") && CastingTools.canCast(url: "file:///tmp/x.mp4"), "网络/本地片源可投屏")
check(!CastingTools.canCast(url: "https://a/movie.iso") && !CastingTools.canCast(url: "https://a/BDMV/index"), "ISO/蓝光不可投屏")
check(CastingTools.displayName("  客厅电视  ") == "客厅电视" && CastingTools.displayName("  ") == "未知设备", "设备名回退")
check(CastingTools.kindLabel("airplay") == "AirPlay" && CastingTools.kindLabel("dlna") == "DLNA", "设备类型标签")
let d1 = CastingDevice(id: "a", name: "电视A", kind: "airplay")
let d2 = CastingDevice(id: "a", name: "电视A", kind: "airplay")
let d3 = CastingDevice(id: "b", name: "电视B", kind: "dlna")
check(CastingTools.dedupe([d1, d2, d3]).count == 2, "设备去重")

// 40. 豆瓣热榜（DoubanTools）
let doubanHTML = """
<li class="item"><a href="https://movie.douban.com/subject/1292052/"><img src="https://img/p1.jpg" alt="肖申克的救赎"></a><span class="rating_num">9.7</span></li>
<li class="item"><a href="https://movie.douban.com/subject/1291546/"><img src="https://img/p2.jpg" alt="霸王别姬"></a><span class="rating_num">9.6</span></li>
"""
let douban = DoubanTools.parseHotHTML(doubanHTML)
check(douban.count == 2, "豆瓣榜单解析条数")
check(douban.first?.title == "肖申克的救赎" && douban.first?.rank == 1, "豆瓣条目标题与排名")
check(douban.first?.id == "1292052" && douban.first?.rating == "9.7", "豆瓣条目 ID 与评分")
check(DoubanTools.ratingFraction("9.7") == 0.97 && DoubanTools.ratingFraction("8") == 0.8 && DoubanTools.ratingFraction("bad") == 0, "评分归一化")
check(DoubanTools.parseHotHTML("<html></html>").isEmpty, "空榜单解析为空")

// 41. TMDB（TmdbTools）
var tmdb = TmdbConfig()
check(!TmdbTools.isValid(tmdb), "空 API Key 无效")
tmdb.apiKey = "abc123"
check(TmdbTools.isValid(tmdb), "有 API Key 有效")
check(TmdbTools.posterURL(path: "/poster.jpg", config: tmdb)?.absoluteString == "https://image.tmdb.org/t/p/w500/poster.jpg", "海报 URL 构造")
var tmdb2 = TmdbConfig(); tmdb2.imageBase = "https://proxy.example/tmdb"; tmdb2.posterSize = "w342"
check(TmdbTools.posterURL(path: "poster.jpg", config: tmdb2)?.absoluteString == "https://proxy.example/tmdb/w342/poster.jpg", "自定义反代与尺寸")
check(TmdbTools.posterURL(path: "", config: tmdb) == nil, "空 path 返回 nil")
check(TmdbTools.matchScore(query: "肖申克的救赎", candidate: "肖申克的救赎") == 100, "标题完全匹配")
check(TmdbTools.matchScore(query: "The Matrix", candidate: "the-matrix") == 100, "去符号后匹配")
check(TmdbTools.matchScore(query: "阿凡达", candidate: "阿凡达2") == 80, "包含匹配")
check(TmdbTools.matchScore(query: "abc", candidate: "xyz") == 0, "不匹配返回 0")
let cands: [(item: String, title: String)] = [("a", "哈利波特1"), ("b", "哈利波特与魔法石")]
check(TmdbTools.bestMatch(query: "哈利波特与魔法石", candidates: cands) == "b", "最佳匹配")
check(TmdbTools.yearMatches("2020", "2021") && !TmdbTools.yearMatches("2020", "2023"), "年份匹配容差")

// 42. WebDAV（WebDavTools）
check(WebDavTools.validServer("https://dav.example.com") && WebDavTools.validServer("http://192.168.1.1:5005"), "WebDAV 地址校验")
check(!WebDavTools.validServer("ftp://a.com") && !WebDavTools.validServer("not url"), "非法 WebDAV 地址")
check(WebDavTools.normalizePath("movies/") == "/movies" && WebDavTools.normalizePath("/") == "/", "远程路径规范化")
check(WebDavTools.fileURL(server: "https://dav.example.com/", path: "movies/a.mkv")?.absoluteString == "https://dav.example.com/movies/a.mkv", "WebDAV 文件 URL")
check(WebDavTools.isVideo("film.MKV") && WebDavTools.isVideo("x.mp4") && !WebDavTools.isVideo("x.txt"), "视频文件识别")
check(WebDavTools.isSubtitle("a.srt") && WebDavTools.isSubtitle("b.ass") && !WebDavTools.isSubtitle("c.mp4"), "字幕文件识别")
var wd = WebDavConfig(); check(WebDavTools.status(config: wd) == "未配置", "WebDAV 未配置状态")
wd.server = "https://dav.example.com"; check(WebDavTools.status(config: wd).contains("匿名"), "WebDAV 匿名状态")

// 43. Python 源（PythonSourceTools）
check(PythonSourceTools.isPythonFile("csp_demo.py") && !PythonSourceTools.isPythonFile("demo.js"), "Python 文件识别")
check(PythonSourceTools.sourceName(from: "csp_我的源.py") == "我的源", "源名称去前缀")
check(PythonSourceTools.sourceName(from: "plain.py") == "plain", "普通源名称")
let pyItems = [("a.py", "def init(self): pass"), ("a.py", "class A: pass"), ("b.js", "var x=1;"), ("csp_c.py", "import requests")]
let pyParsed = PythonSourceTools.filter(pyItems)
check(pyParsed.count == 2, "批量过滤去重（.py 且按名称）")
check(pyParsed.map { $0.name } == ["a", "c"], "过滤后源名称")
check(PythonSourceTools.looksValid("def init(self): pass") && !PythonSourceTools.looksValid("hello"), "Python 内容校验")

// 44. 动画偏好（AnimationTools）
check(AnimationTools.duration(.none) == 0 && AnimationTools.duration(.fade) == 0.25 && AnimationTools.duration(.slide) == 0.3, "动画时长")
check(AnimationTools.fadeIntensity(.standard) == 1.0 && AnimationTools.fadeIntensity(.subtle) == 0.5 && AnimationTools.fadeIntensity(.none) == 0, "导航淡入强度")
check(PlaybackAnimStyle.from("bogus") == .fade && NavFadeMode.from("bogus") == .standard, "动画偏好解析回退")
check(PlaybackAnimStyle.allCases.count == 4 && NavFadeMode.allCases.count == 3, "动画选项数量")

// 45. 按键控制（KeyControlTools）
check(KeyControlTools.seekStep(key: "left") == 5 && KeyControlTools.seekStep(key: "up") == 10, "方向键跳转步长")
check(KeyControlTools.seekStep(key: "enter") == nil, "未知键无跳转")
check(KeyControlTools.volumeStep(key: "volumeUp") == 0.05 && KeyControlTools.volumeStep(key: "volumeDown") == -0.05, "音量键步长")
check(KeyControlTools.clampedSeek(current: 100, delta: 5, duration: 200) == 105, "跳转钳制在上限内")
check(KeyControlTools.clampedSeek(current: 199, delta: 10, duration: 200) == 200, "跳转钳制到时长")
check(KeyControlTools.clampedSeek(current: 3, delta: -10, duration: 200) == 0, "跳转钳制到 0")

// 46. 追剧筛选增强（TrackingCalendarTools.todayOnly）
let tToday = TrackingTools.makeEntry(video: mkVideo("今天", remark: "", episodes: 1), now: now)
let tOld = TrackingTools.makeEntry(video: mkVideo("旧", remark: "", episodes: 1), now: now.addingTimeInterval(-3 * 86400))
check(TrackingCalendarTools.todayOnly([tToday, tOld], now: now, calendar: cal).count == 1, "只看今天筛选")
check(TrackingCalendarTools.filter([tToday, tOld], mode: 0, now: now, calendar: cal).count == 2, "筛选模式 0 全部")
check(TrackingCalendarTools.filter([tToday, tOld], mode: 2, now: now, calendar: cal).map { $0.video.name } == ["今天"], "筛选模式 2 只看今天")

// 47. 预加载（PreloadTools）
check(PreloadTools.nextIndex(current: 0, count: 3) == 1 && PreloadTools.nextIndex(current: 2, count: 3) == nil, "下一集索引")
check(PreloadTools.shouldPreload(enabled: true, hasNext: true, isLive: false), "预加载条件满足")
check(!PreloadTools.shouldPreload(enabled: false, hasNext: true, isLive: false) && !PreloadTools.shouldPreload(enabled: true, hasNext: true, isLive: true), "关闭/直播不预加载")
check(PreloadTools.cacheKey("http://a/1") == "arcane.preload.http://a/1", "预加载缓存键")
check(PreloadTools.evict(["a", "b", "c", "d"], max: 3) == ["b", "c", "d"], "预加载 FIFO 淘汰")

// 48. 图片保护（ImageGuard）
check(ImageGuard.isSafe("https://a/p.jpg") && ImageGuard.isSafe("http://a/p.jpg"), "安全封面地址")
check(!ImageGuard.isSafe("javascript:alert(1)") && !ImageGuard.isSafe("data:text/html,x"), "危险 scheme 拒绝")
check(ImageGuard.normalize("//cdn/p.jpg") == "https://cdn/p.jpg", "协议相对地址补全")
check(ImageGuard.normalize("javascript:alert(1)").isEmpty, "非法封面规范化为空")

// 49. 小窗/画中画（MiniPlayerTools）
check(MiniPlayerTools.shouldOpen(enabled: true, pullDistance: 150, isScrollingDown: true), "下拉超阈值触发小窗")
check(!MiniPlayerTools.shouldOpen(enabled: false, pullDistance: 150, isScrollingDown: true), "开关关闭不触发")
check(!MiniPlayerTools.shouldOpen(enabled: true, pullDistance: 50, isScrollingDown: true), "下拉不足不触发")
check(!MiniPlayerTools.shouldOpen(enabled: true, pullDistance: 150, isScrollingDown: false), "上滑不触发")
check(MiniPlayerTools.badgeText(title: "片名", episode: "第1集") == "片名 · 第1集", "徽章标题")
check(MiniPlayerTools.badgeText(title: "片名", episode: "").count <= 24, "徽章标题截断")
check(MiniPlayerTools.pipAvailable(systemSupported: true, hasURL: true, isLive: false), "画中画可用")
check(!MiniPlayerTools.pipAvailable(systemSupported: false, hasURL: true, isLive: false) && !MiniPlayerTools.pipAvailable(systemSupported: true, hasURL: true, isLive: true), "画中画不可用条件")
check(MiniPlayerTools.size(width: 240).height == 135, "小窗 16:9 尺寸")

// 50. 直播批量（LiveBatchTools）
let batchText = "央视一套,https://a/cctv1.m3u8\nhttps://a/cctv2.m3u8\n财经,https://a/finance.m3u8\n无效的源\n央视一套,https://a/cctv1.m3u8"
let batch = LiveBatchTools.parseLines(batchText)
check(batch.count == 3, "批量解析 3 个有效源（去重、忽略无效）")
check(batch.first?.name == "央视一套" && batch.first?.url == "https://a/cctv1.m3u8", "名称+地址解析")
check(batch[1].url == "https://a/cctv2.m3u8", "纯地址解析回退名称")
let existing = [LiveSubscription(name: "已有", url: "https://a/old.m3u8")]
let batchMerged = LiveBatchTools.merge(batch, into: existing)
check(batchMerged.count == 4 && batchMerged.first?.url == "https://a/cctv1.m3u8", "批量合并新源在前、按 URL 去重")

// 51. 热搜榜（HotSearchTools）
let hotHist = [
    SearchHistoryEntry(keyword: "三体", date: now),
    SearchHistoryEntry(keyword: "三体", date: now),
    SearchHistoryEntry(keyword: "庆余年", date: now),
    SearchHistoryEntry(keyword: "三体", date: now),
]
let hot = HotSearchTools.topKeywords(from: hotHist)
check(hot.count == 2 && hot.first?.keyword == "三体" && hot.first?.count == 3, "热搜按词频排序")
check(HotSearchTools.badge(3) == "热" && HotSearchTools.badge(1).isEmpty, "热搜徽章")
check(HotSearchTools.topKeywords(from: [], limit: 8).isEmpty, "空历史热搜为空")

// 52. 其它站源（OtherSourcesTools）
let curV = mkVideo("同一部剧", remark: "", episodes: 1)
var otherV = mkVideo("同一部剧", remark: "", episodes: 1); // 同名不同站
otherV = CmsVideo(id: otherV.id, name: otherV.name, pic: otherV.pic, remark: otherV.remark, year: otherV.year, typeName: otherV.typeName, area: otherV.area, lang: otherV.lang, actor: otherV.actor, director: otherV.director, content: otherV.content, playFrom: otherV.playFrom, episodes: otherV.episodes, siteKey: "site2")
var diffV = mkVideo("别的剧", remark: "", episodes: 1)
diffV = CmsVideo(id: diffV.id, name: diffV.name, pic: diffV.pic, remark: diffV.remark, year: diffV.year, typeName: diffV.typeName, area: diffV.area, lang: diffV.lang, actor: diffV.actor, director: diffV.director, content: diffV.content, playFrom: diffV.playFrom, episodes: diffV.episodes, siteKey: "site2")
let others = OtherSourcesTools.sameTitleDifferentSite(results: [curV, otherV, diffV], current: curV)
check(others.count == 1 && others.first?.siteKey == "site2", "同名不同站源筛选")
check(OtherSourcesTools.groupBySite([otherV, diffV]).count == 1, "其它站源按站 key 分组")
check(OtherSourcesTools.shouldPrompt(name: "某剧", episodeCount: 0) && !OtherSourcesTools.shouldPrompt(name: "某剧", episodeCount: 3), "无剧集时提示搜索其它站源")

// 53. 直播搜索/分组（LiveSearchTools / LiveGroupLockStore）
let ch1 = LiveChannel(name: "CCTV-1 综合", url: "http://a/1", group: "央视")
let ch2 = LiveChannel(name: "湖南卫视", url: "http://a/hn", group: "卫视")
let ch3 = LiveChannel(name: "体育频道", url: "http://a/sport", group: "VIP体育")
let chs = [ch1, ch2, ch3]
check(LiveSearchTools.search(chs, keyword: "cctv").count == 1 && LiveSearchTools.search(chs, keyword: "cctv").first?.name == "CCTV-1 综合", "直播频道名搜索")
check(LiveSearchTools.search(chs, keyword: "卫视").count == 1 && LiveSearchTools.search(chs, keyword: "央视").count == 1, "直播分组搜索")
check(LiveSearchTools.search(chs, keyword: "a/hn").count == 1, "直播地址搜索")
check(LiveSearchTools.search(chs, keyword: " ").count == 3, "空关键字返回全部")
check(Set(LiveSearchTools.groups(chs)) == Set(["央视", "卫视", "VIP体育"]), "分组列表")
check(LiveSearchTools.inGroup(chs, group: "央视").count == 1, "按分组过滤")
check(LiveSearchTools.isLockedGroup("VIP体育") && !LiveSearchTools.isLockedGroup("央视"), "付费分组识别")
check(LiveSearchTools.unlockedGroups(chs, unlocked: []).count == 2, "未解锁时隐藏付费分组")
check(LiveSearchTools.unlockedGroups(chs, unlocked: ["VIP体育"]).count == 3, "解锁后显示付费分组")
var lockDigits = ""
for scalar in "VIP体育".unicodeScalars { lockDigits += String(scalar.value % 10) }
check(LiveGroupLockStore.verify(password: lockDigits + "2026", forGroup: "VIP体育"), "分组解锁口令校验")
check(!LiveGroupLockStore.verify(password: "wrong", forGroup: "VIP体育"), "错误口令拒绝")

// 54. TMDB 结果解析（TmdbClient.parseResult）
let tmdbJSON: [String: Any] = [
    "id": 123, "title": "测试电影", "release_date": "2024-05-01",
    "poster_path": "/abc.jpg", "overview": "简介", "vote_average": 8.5
]
let tmdbResult = TmdbTools.parseResult(tmdbJSON)
check(tmdbResult?.id == 123 && tmdbResult?.title == "测试电影", "TMDB 条目解析")
check(tmdbResult?.year == "2024" && tmdbResult?.posterPath == "/abc.jpg", "TMDB 年份与封面路径")
check(tmdbResult?.voteAverage == 8.5 && tmdbResult?.overview == "简介", "TMDB 评分与简介")
let tmdbTV: [String: Any] = ["id": 9, "name": "剧集名", "first_air_date": "2023-01-01"]
check(TmdbTools.parseResult(tmdbTV)?.title == "剧集名" && TmdbTools.parseResult(tmdbTV)?.year == "2023", "TMDB 电视剧字段回退")
check(TmdbTools.parseResult(["id": 0]) == nil && TmdbTools.parseResult("bad") == nil, "TMDB 非法条目返回 nil")

// 55. 播出日历（ScheduleTools）
check(ScheduleTools.weekday(from: "每周五更新") == 5 && ScheduleTools.weekday(from: "周日更新") == 7, "更新日推断（中文）")
check(ScheduleTools.weekday(from: "Monday 更新") == 1 && ScheduleTools.weekday(from: "Friday") == 5, "更新日推断（英文）")
check(ScheduleTools.weekday(from: "已完结") == nil, "无更新日返回 nil")
let schedShow = TrackingTools.makeEntry(video: mkVideo("周五剧", remark: "每周五更新", episodes: 5), now: now)
let scheds = ScheduleTools.generate(for: [schedShow], from: now, days: 14, calendar: cal)
check(scheds.count >= 2 && scheds.first?.episode == 6, "生成排期（下集从最新+1）")
check(scheds.allSatisfy { cal.dateComponents([.weekday], from: $0.airDate).weekday == 5 }, "排期日期均为周五")
check(ScheduleTools.groupByDay(scheds, calendar: cal).count == scheds.count, "排期按日期分组")
check(ScheduleTools.title(EpisodeSchedule(showName: "剧", episode: 3, airDate: now)) == "第 3 集", "排期标题")
check(ScheduleTools.title(EpisodeSchedule(showName: "剧", episode: 3, airDate: now, title: "大结局")) == "大结局", "排期自定义标题")

// 56. 播放手势（GestureTools）
check(GestureTools.horizontalAction(startX: 100, screenWidth: 400) == "speed" && GestureTools.horizontalAction(startX: 300, screenWidth: 400) == "seek", "左右半屏手势")
check(GestureTools.volume(from: 0.5, dy: -100) == 1.0 && GestureTools.volume(from: 0.5, dy: 100) == 0.0, "上下滑音量钳制")
check(GestureTools.volume(from: 0.5, dy: -20) == 0.6, "小幅上滑音量")
check(GestureTools.doubleTapAction(x: 50, screenWidth: 400) == "back10", "左侧双击后退")
check(GestureTools.doubleTapAction(x: 350, screenWidth: 400) == "forward10", "右侧双击前进")
check(GestureTools.doubleTapAction(x: 200, screenWidth: 400) == "togglePlay", "中间双击暂停")
check(GestureTools.seekTime(current: 100, delta: 10, duration: 200) == 110, "跳转时间")
check(GestureTools.seekTime(current: 195, delta: 10, duration: 200) == 200, "跳转钳制到时长")
check(GestureTools.seekTime(current: 5, delta: -10, duration: 200) == 0, "跳转钳制到 0")

// 57. 字幕样式与双字幕（HexColorTools / DualSubtitleTools）
let hc = HexColorTools.components("#FF8000")
check(abs(hc.r - 1.0) < 0.01 && abs(hc.g - 128.0/255.0) < 0.01 && hc.b < 0.01, "十六进制颜色解析")
check(HexColorTools.isValid("FFFFFF") && HexColorTools.isValid("#FF4ACF8C") && !HexColorTools.isValid("XYZ"), "颜色合法性校验")
let prim = [SubtitleCue(id: 0, start: 1, end: 3, text: "主字幕")]
let sec = [SubtitleCue(id: 0, start: 1, end: 3, text: "Sec")]
let dual = DualSubtitleTools.combine(primary: prim, secondary: sec, at: 2)
check(dual.count == 2 && dual[0].isSecondary == false && dual[1].isSecondary == true, "双字幕组合与次序")
check(DualSubtitleTools.combine(primary: prim, secondary: [], at: 2).count == 1, "无次字幕时只有主字幕")
let offset = DualSubtitleTools.applyOffset(sec, offset: 0.5)
check(offset.first?.start == 1.5 && offset.first?.end == 3.5 && offset.first?.text == "Sec", "次字幕时间轴偏移")
var style = SubtitleStyle()
check(style.fontSize == 18 && style.secondaryEnabled == false && style.backgroundOpacity == 0.55, "字幕样式默认值")

// 58. 线路徽章包（BadgePack 解析 / 匹配引擎 / 内置离线资源）
func badgePackResourceURL(_ relative: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // parser_smoke
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // ArcaneIOS
        .appendingPathComponent("Resources")
        .appendingPathComponent("badge-builtin")
        .appendingPathComponent(relative)
}
do {
    let expectedPacks: [(id: String, path: String, total: Int, enabled: Int)] = [
        ("xp-f830", "packs/xp-f830.json", 64, 63),
        ("obsidian", "packs/obsidian.json", 261, 261),
        ("glow", "glow.json", 260, 220),
        ("xp-f4f7", "packs/xp-f4f7.json", 31, 31),
        ("xp-1e22", "packs/xp-1e22.json", 39, 39),
    ]
    var packs: [String: BadgePack] = [:]
    var allCountsOK = true
    for item in expectedPacks {
        let data = try Data(contentsOf: badgePackResourceURL(item.path))
        let pack = try BadgePackCodec.decode(data)
        packs[item.id] = pack
        if pack.filters.count != item.total || pack.filters.filter({ $0.isEnabled }).count != item.enabled || pack.groups.isEmpty { allCountsOK = false }
    }
    check(allCountsOK, "五个徽章包解析规则数/启用数/分组一致（64+261+260+31+39=655）")
    check(BadgePackCatalog.builtin.count == 5
          && BadgePackCatalog.builtin[0].id == "xp-f830"
          && BadgePackCatalog.builtin[1].id == "obsidian"
          && BadgePackCatalog.defaultPackID == "xp-f830",
          "徽章包顺序：Gold 默认第一、Obsidian 第二")
    let iconMap = try BadgePackCodec.iconMap(from: Data(contentsOf: badgePackResourceURL("icon-map.json")))
    var iconsComplete = true
    var iconCount = 0
    for item in expectedPacks {
        guard let pack = packs[item.id], let mapping = iconMap[item.id] else { iconsComplete = false; continue }
        for rule in pack.filters {
            guard let rel = mapping[rule.id] else { iconsComplete = false; continue }
            if FileManager.default.fileExists(atPath: badgePackResourceURL(rel).path) { iconCount += 1 } else { iconsComplete = false }
        }
    }
    check(iconsComplete && iconCount == 655, "655 条规则都能在本地找到对应图标文件")

    check(BadgePackMatcher.explicitResolutions(in: "超清4K HDR10") == ["4k"], "中文紧邻的 4K 仍能识别")
    check(BadgePackMatcher.explicitResolutions(in: "720P 1080P") == ["720p", "1080p"], "多个显式分辨率都识别")
    check(BadgePackMatcher.explicitResolutions(in: "HD 蓝光原盘").isEmpty, "无显式分辨率时返回空集")

    let syntheticPack = BadgePack(groups: [
        BadgePackGroup(id: "resolution", name: "Resolution", color: nil, borderColor: nil, isExpanded: nil),
        BadgePackGroup(id: "hdr", name: "HDR & Colour", color: nil, borderColor: nil, isExpanded: nil),
    ], filters: [
        BadgePackRule(id: "res-4k", groupId: "resolution", name: "4K UHD", pattern: "(?i)4k", imageURL: nil, tagColor: nil, borderColor: nil, textColor: nil, tagStyle: nil, isEnabled: true, type: "filter"),
        BadgePackRule(id: "hdr", groupId: "hdr", name: "HDR", pattern: "(?i)hdr", imageURL: nil, tagColor: nil, borderColor: nil, textColor: nil, tagStyle: nil, isEnabled: true, type: "filter"),
        BadgePackRule(id: "off", groupId: "hdr", name: "已禁用", pattern: "(?i).*", imageURL: nil, tagColor: nil, borderColor: nil, textColor: nil, tagStyle: nil, isEnabled: false, type: "filter"),
    ])
    check(BadgePackMatcher.match("720P 4K修复版", pack: syntheticPack).isEmpty, "720P 线路不被 4K 规则误标")
    check(BadgePackMatcher.primary("4K HDR 蓝光", pack: syntheticPack)?.id == "res-4k", "命中时分辨率徽章优先")
    check(BadgePackMatcher.match("4K HDR 蓝光", pack: syntheticPack).map { $0.id } == ["res-4k", "hdr"], "默认最多两条且禁用规则不生效")
    check(BadgePackMatcher.match("4K HDR 蓝光", pack: syntheticPack, max: 1).count == 1, "max 参数限制命中条数")
    check(BadgePackMatcher.claimedResolution(of: syntheticPack.filters[0]) == "4k", "规则分辨率归属可从名称/编号识别")

    if let gold = packs["xp-f830"] {
        check(BadgePackMatcher.primary("2160p HDR10 10bit", pack: gold)?.id == "uhd", "Gold：2160p HDR10 命中 4K 规则")
        check(BadgePackMatcher.primary("720P", pack: gold)?.id == "hd", "Gold：720P 命中 720p 规则而不是 4K")
        check(BadgePackMatcher.match("720P 4K修复版", pack: gold).allSatisfy { $0.id != "uhd" }, "Gold：显式 720P 时 4K 规则被排除")
        check(!BadgePackMatcher.label("2160p HDR10 10bit", pack: gold).isEmpty, "Gold：标签拼接非空")
    }
    if let glow = packs["glow"] {
        check(BadgePackMatcher.primary("2160P HDR", pack: glow)?.id == "res-4k", "Glow Bar：2160P 命中 4K 规则")
        check(BadgePackMatcher.primary("720P", pack: glow)?.id == "res-720p", "Glow Bar：720P 命中 720p 规则")
    }
    if let obsidian = packs["obsidian"] {
        check(BadgePackMatcher.primary("1080P", pack: obsidian)?.id == "1080p", "Obsidian：1080P 命中 1080p 规则")
    }
    let scaleDefault = BadgePackStore.defaultSizeScale
    check(scaleDefault == 0.6 && BadgePackStore.sizeRange == 0.3...1.0, "线路徽章默认大小 60%（30%~100%）")
    check(BadgePackStore.activePackKey == "arcane.mod.line_badge_pack" && BadgePackStore.sizeKey == "arcane.mod.line_badge_size", "徽章包偏好键名固定")
} catch {
    check(false, "读取内置徽章包资源失败：\(error)")
}

// 59. 详情页海报池（无字优先 / 20 张上限 / 固定·随机·轮播 / 8 秒单链计时守卫）
let rawPosters: [[String: Any]] = [
    ["file_path": "/zh1.jpg", "iso_639_1": "zh", "vote_average": 9.0],
    ["file_path": "/en1.jpg", "iso_639_1": "en", "vote_average": 8.0],
    ["file_path": "/none1.jpg", "iso_639_1": NSNull(), "vote_average": 5.0],
    ["file_path": "/none2.jpg", "vote_average": 7.0],
    ["file_path": "/none1.jpg", "iso_639_1": "xx", "vote_average": 9.9],
    ["bad": 1],
]
let parsedPosters = PosterPool.parsePosters(rawPosters)
check(parsedPosters.count == 5 && parsedPosters[2].isTextless && !parsedPosters[0].isTextless, "海报条目解析与无字识别")
let builtPool = PosterPool.build(from: parsedPosters)
check(builtPool == ["/none2.jpg", "/none1.jpg", "/zh1.jpg", "/en1.jpg"], "海报池：无字优先、评分降序、去重、有字补齐")
let manyPosters = (0..<30).map { TmdbPoster(filePath: "/p\($0).jpg", language: nil, voteAverage: Double($0)) }
check(PosterPool.build(from: manyPosters).count == 20 && PosterPool.build(from: manyPosters).first == "/p29.jpg", "海报池最多 20 张且取评分最高的")
let imagesResponse: [String: Any] = ["images": ["posters": rawPosters]]
check(PosterPool.parsePosters(imagesResponse).count == 5, "解析整个 images 响应")
check(PosterDisplayMode.from("carousel") == .carousel && PosterDisplayMode.from("weird") == .fixed && PosterPoolStore.defaultMode == .fixed, "海报展示模式解析与默认固定")
check(PosterPoolPicker.initialIndex(mode: .fixed, poolCount: 5, fixedIndex: 9, random: { 3 }) == 4, "固定模式越界钳制到末张")
check(PosterPoolPicker.initialIndex(mode: .random, poolCount: 5, random: { 3 }) == 3 && PosterPoolPicker.initialIndex(mode: .random, poolCount: 5, random: { 99 }) == 4, "随机模式按随机数取图并钳制")
check(PosterPoolPicker.initialIndex(mode: .carousel, poolCount: 5, random: { 3 }) == 0 && PosterPoolPicker.initialIndex(mode: .carousel, poolCount: 0, random: { 3 }) == 0, "轮播模式从第一张开始、空池为 0")
check(PosterPoolPicker.nextIndex(mode: .carousel, currentIndex: 4, poolCount: 5) == 0 && PosterPoolPicker.nextIndex(mode: .carousel, currentIndex: 1, poolCount: 5) == 2, "轮播循环到下一张")
check(PosterPoolPicker.nextIndex(mode: .fixed, currentIndex: 2, poolCount: 5) == 2 && PosterPoolPicker.nextIndex(mode: .random, currentIndex: 9, poolCount: 5) == 4, "非轮播模式不自动翻页")
var posterGuard = PosterCarouselGuard()
let posterToken1 = posterGuard.restart()
check(posterGuard.consumeFlip(token: posterToken1, now: 100) == true && posterGuard.consumeFlip(token: posterToken1, now: 105) == false, "轮播最小间隔守卫：8 秒内不连翻")
check(posterGuard.consumeFlip(token: posterToken1, now: 108) == true, "满 8 秒允许翻页")
let posterToken2 = posterGuard.restart()
check(posterGuard.consumeFlip(token: posterToken1, now: 200) == false && posterGuard.consumeFlip(token: posterToken2, now: 200) == true, "代次令牌：旧计时链失效、新链生效")
check(PosterCarouselGuard.interval == 8 && PosterPool.maxCount == 20 && PosterPoolStore.modeKey == "arcane.mod.tmdb_poster_mode", "轮播 8 秒、池子上限 20、偏好键固定")

// 60. 站点删除名单按订阅隔离 + 更新订阅恢复已删站点（beta135）
var hiddenSites = SubscriptionHiddenSites()
hiddenSites.delete("a", for: "sub1")
hiddenSites.delete("b", for: "sub1")
hiddenSites.delete("a", for: "sub2")
check(hiddenSites.hiddenKeys(for: "sub1") == ["a", "b"] && hiddenSites.hiddenKeys(for: "sub2") == ["a"], "删除名单按订阅隔离")
check(hiddenSites.hiddenKeys(for: "sub3").isEmpty && hiddenSites.hiddenCount(for: "sub1") == 2, "未删除的订阅名单为空、计数正确")
hiddenSites.restoreOnUpdate(subscriptionID: "sub1")
check(hiddenSites.hiddenKeys(for: "sub1").isEmpty && hiddenSites.hiddenKeys(for: "sub2") == ["a"], "更新订阅恢复已删站点且不影响其它订阅")
hiddenSites.restoreAll(for: "sub2")
check(hiddenSites.hiddenKeys(for: "sub2").isEmpty, "手动恢复全部只清当前订阅")
hiddenSites.delete("c", for: "sub2")
hiddenSites.removeSubscription("sub2")
check(hiddenSites.hiddenKeys(for: "sub2").isEmpty, "删除订阅时清理该订阅名单")
let migratedHidden = SubscriptionHiddenSites.migrated(legacyKeys: ["old1", "old2"], to: "sub9")
check(migratedHidden.hiddenKeys(for: "sub9") == ["old1", "old2"] && migratedHidden.hiddenKeys(for: "sub1").isEmpty, "旧版全局名单迁移到当前订阅")
let migratedNone = SubscriptionHiddenSites.migrated(legacyKeys: ["x"], to: nil)
check(migratedNone.bySubscription.isEmpty, "无当前订阅时旧名单不归到任何订阅")
check(SiteDeleteStore.bySubscriptionKey == "arcane.siteDeletedBySub.v1" && SubscriptionHiddenSites.empty.bySubscription.isEmpty, "按订阅名单存储键固定、空名单为空")

// 61. 首页长按删除确认守卫与文案（beta104 / beta134）
check(SiteDeleteGuard.canRequestDelete(deleteEnabled: true, hasActiveSubscription: true)
      && !SiteDeleteGuard.canRequestDelete(deleteEnabled: false, hasActiveSubscription: true)
      && !SiteDeleteGuard.canRequestDelete(deleteEnabled: true, hasActiveSubscription: false),
      "首页长按删除仅在开关开启且有当前订阅时弹确认窗")
check(SiteDeleteGuard.confirmTitle(siteName: "测试站") == "删除站点「测试站」？"
      && SiteDeleteGuard.confirmMessage().contains("更新该订阅后会回来"),
      "删除确认窗文案写明更新订阅后会回来")

// 62. 站点运行类型识别（JS / Python / JAR）与 Python 源导入（对应 Android Site.isTvBoxJs / isFongmiPython / isFongmiSpider）
do {
    let cfg = try TVBoxConfigParser.parse(text: """
    {"sites":[{"key":"js1","name":"JS源","type":3,"api":"https://example.com/drpy.js"},{"key":"js2","name":"JS带参数","type":3,"api":"https://example.com/drpy.js?v=1#x"},{"key":"py1","name":"Py源","type":3,"api":"https://example.com/a.py"},{"key":"jar1","name":"Jar源","type":3,"api":"csp_DoubanSearch"},{"key":"cms1","name":"采集","type":0,"api":"https://example.com/api.php/provide/vod"}]}
    """)
    let js = cfg.sites[0], jsQ = cfg.sites[1], py = cfg.sites[2], jar = cfg.sites[3], cms = cfg.sites[4]
    check(js.isJSSource && js.isSpider && !js.isJarSpider && !js.isPythonSource, "api 以 .js 结尾识别为 TVBox JS 源")
    check(jsQ.isJSSource && !jsQ.isJarSpider, "带查询串/锚点的 .js 地址仍识别为 JS 源")
    check(py.isPythonSource && !py.isJSSource && !py.isJarSpider && py.isSpider, ".py 结尾识别为 FongMi Python 源")
    check(jar.isJarSpider && !jar.isJSSource && !jar.isPythonSource && jar.isSpider, "csp_ 类名识别为 Android JAR 爬虫源")
    check(cms.isCms && !cms.isSpider, "HTTP 采集源不受影响")
} catch {
    check(false, "站点类型解析失败：\(error)")
}
check(PythonSourceTools.decodeText("print('你好')".data(using: .utf8)!) == "print('你好')", "Python 源 UTF-8 文本解码")
let pyFiltered = PythonSourceTools.filter([("csp_Demo.py", "def main(): pass"), ("notes.txt", "x"), ("py_Demo.py", "class A: pass"), ("csp_Other.py", "import os")])
check(pyFiltered.count == 2 && pyFiltered[0].name == "Demo" && pyFiltered[1].name == "Other", "Python 源批量过滤只留 .py 且按源名去重")

// 63. Python 源文件名映射（站点 api ↔ 本地导入的 .py；嵌入式 CPython 运行时）
check(PythonSourceTools.localFileName(forAPI: "csp_DoubanSearch") == "csp_DoubanSearch.py", "csp_ 类名映射到同名 .py")
check(PythonSourceTools.localFileName(forAPI: "https://example.com/src/foo.py?v=1#x") == "foo.py", "远程 .py 地址取最后一段作文件名")
check(PythonSourceTools.localFileName(forAPI: "https://example.com/src/bar.py") == "bar.py", ".py 文件名保持")
check(PythonSourceTools.localFileName(forAPI: "  ") == nil, "空 api 无候选文件名")
check(PythonSourceTools.candidateFileNames(forAPI: "csp_DoubanSearch") == ["csp_DoubanSearch.py"], "候选文件名列表")
check(PythonSourceTools.localFileName(forAPI: "py_Demo") == "py_Demo.py", "Python 源名补 .py")

print(failures == 0 ? "\nALL PASS" : "\nFAILURES: \(failures)")
exit(failures == 0 ? 0 : 1)
