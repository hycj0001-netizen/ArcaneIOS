# Android（Arcane mod 1.0.60beta107）→ iOS 功能对照与实现矩阵

来源：完整源码包 `Arcane1060beta107-full-code.7z`（7 个 smali 包，31943 类）+ 120 个界面类解出的 1505 条中文文案（见 `Docs/android-ui-strings.json`）。
状态标记：✅ iOS 已实现　🟡 部分实现　⬜ 未实现

## 一、官方宿主（`com.arcane.android.*`，smali_classes3/4）

| Android 页面/模块 | 关键类 | iOS 对应 | 状态 |
|---|---|---|---|
| 首页（轮播、推荐、历史观看、追剧、搜索站源） | `HomeScreenKt`（1600 KB） | `HomeView`：站点横条/最新/分类/网格/下拉刷新 + Hero 轮播 + 历史观看横条 + 追剧横条 | 🟡 轮播/历史/追剧/搜索站源快捷入口/推荐排序/豆瓣热榜/TMDB 匹配已做 |
| 搜索（聚合、搜索历史、热搜、置顶来源、并发数、网格/列表切换） | `BrowseScreensKt`、`SearchPages`、`SearchGroup` | `SearchView` 聚合搜索 | 🟡 搜索历史/置顶来源/视图切换/热搜榜（按词频）/并发站源数可配置（2~12）已做 |
| 详情（简介展开/收起、选集、换线、同片其它站源、TMDB 季/演员、猜你喜欢） | `DetailAndPersonKt`、`DetailEpisodesKt`、`DetailPage` | `DetailView` | ✅ 简介展开/收起 + 选集倒序/跳转/精简集名 + 其它站源搜索 + 猜你喜欢；演员/TMDB 季信息未做 |
| 播放器（内核切换、线路、选集、字幕、音轨、倍速、画中画、投屏、锁屏、跳过片头片尾、屏幕比例、长按倍速、弹幕） | `PlayerScreenKt`（3345 KB） | `PlayerView`（AVPlayer + VLC） | 🟡 有内核切换/倍速/选集/画中画/AirPlay/字幕音轨选择/长按倍速/播放信息/自动下一集/跳过片头片尾/画面比例/锁定播放器/弹幕（粘贴 XML/JSON 或弹幕 API 模板拉取）；投屏控制/弹幕发送/播放器手势（双击快进快退、上下滑音量、左右滑切集）已做；选集条左侧重播按钮（从头自动播放，AVPlayer/VLC 双内核，画中画不显示）已做 |
| 直播（直播订阅、分组、节目单、咪咕、刷新、搜索直播源） | `LiveScreensKt`、`LiveView` | `LiveView` M3U/TXT 播放 + `EpgSheet` 节目单 + `LiveManagementView` 直播订阅管理 | ✅ 节目单、自定义直播订阅、批量导入、频道搜索、分组筛选与解锁、EPG；咪咕直播未做 |
| 我的（观看活动、最近观看、追剧、日历、类型分布、刷剧 TOP3、观看时长统计） | `ProfileScreenKt`、`WatchLibraryScreensKt` | `MineView` + `WatchStatsView` | 🟡 观看活动统计已做（总数/今日/7天/本月/电影剧集/TOP3/类型分布）+ 观看历史管理（清空未收藏/清空全部/上限生效）+ 追剧日历（按检查日期分组、最近/最早排序、只看有更新）；观看时长统计已接入（播放中按秒累计、TOP5、总时长） |
| 设置/资料库（订阅、站源管理、播放设置、显示、缓存、备份恢复、TMDB、弹幕 API、Python 源、网页主页、主题、日志） | `LibraryScreensKt`（235 条文案） | `MineView` + `ModSettingsView` + `BackupView` | ✅ 订阅/站点/内核/主题/备份恢复(JSON)/缓存管理/运行日志/网页主页（WebHomeView，WKWebView + 地址规范化）/TMDB/线路徽章包（BadgePackSettingsView） |
| 数据模型 | `ArcaneModel`、`WatchEntry`、`PlayerSession` | `AppState`、`WatchHistoryItem` | 🟡 |
| 爬虫/播放桥 | `spider`(182)、`node`(193)、`playback`(372) | `NodeHost`/`JSBridge`/`JSMessageServer` + `JSSpiderClient`/`JSSpiderParser` | 🟡 ① TVBox JS 源（type=3 且 api 以 `.js` 结尾）已可用：内置 APK `assets/js-bootstrap` 引擎引导（旧安装目录自动补齐）、自动启动 Node、`/rpc` 短名契约（init 带顶层 extend / home / category / detail / search / play）与 Android `NodeHost.javaScriptPacket` 对齐，本地真实 `tvbox_js/host.js` 冒烟通过；② `.py` 结尾的 FongMi Python 源与 `csp_` 类名的 Android JAR/DEX 爬虫在 iOS 上没有对应运行环境（无 CPython、无 JVM），会提示真实原因；③ Python 源导入已修复并可落盘持久化；嵌入式 CPython 3.13.15 运行时（以 BieCuiLe 1.2.0 iOS 的 serious_python 资产为底座：Python.framework + python.bundle + 106 个扩展 framework，`Scripts/extract_biecuile_python.py` 还原；ObjC 桥 `ArcanePythonRuntime` + `PythonRuntime` + `PythonSpiderClient`）已接入：api 为 `.py` 的站点与配同名本地 `.py` 的 `csp_` 站点在首页/详情/搜索/追剧/播放全部走 Python；JAR 直接执行、PHP/HTML WebView 源、mpv/FFmpeg 播放栈（BieCuiLe 用 media_kit）仍待做 |
| 局域网/WebDAV/更新 | `lan`(21)、`WebDavStatusSection`、`update` | `WebDavView` + `PythonSourceView` | 🟡 WebDAV 连接配置/PROPFIND 状态检测 + Python 源批量导入（.py 过滤/去重/校验、UTF-8/GB18030 解码、导入落盘 Application Support/ArcanePythonSources 并重启恢复、删除/清空同步）；WebDAV 浏览播放与 py 运行待后续 |

## 二、mod 层（`com.arcane.android.modfix`，49 个顶层类）

| modfix 类 | 功能（由偏好键与文案推断） | iOS 状态 |
|---|---|---|
| `ExactSearch` | 精确搜索（`exact_search`） | ✅ `!关键词` 语法 + 搜索页提示 + 设置默认项 |
| `SiteSearch` | 只搜指定站源（`site_search`） | ✅ `@源名 关键词` 语法 + 搜索站源列表与置顶 |
| `EpisodeList` | 选集列表模式（`episode_list_mode`） | ✅ 详情页正/倒序、精简集名、跳转到第 N 集、网格/列表样式切换 |
| `LineFollow` | 换线跟随（记住线路，换源后跟随） | ✅ LineFollowStore 记住每条影片上次线路并自动选中 |
| `LineProbe` / `LineBadge` / `LineBadgeText` | 线路探测、线路徽章 | ✅ LineBadge 徽章推断 + LineProbe 线路质量评分/探测标签/按质量降序（详情页线路选择器）；**线路徽章包**：还原 APK `assets/badge-builtin` 5 套离线包（Gold 默认第一、Obsidian 第二、Glow Bar、Elite、VoidXO Tinted）共 655 条规则 + 655 个本地图标，正则命中、分辨率防误标（720P 不被 4K 规则误标）、分辨率/HDR 优先排序、大小默认 60%、每包订阅地址可改可重新下载、详情页线路选择实时显示图标徽章 |
| `SubSwitch` / `SubPopup` / `SubtitleKeep` | 字幕切换、字幕弹窗、字幕保持 | ✅ 播放页「字幕 / 音轨」选择面板（AVMediaSelectionGroup）+ 外挂字幕（SRT/VTT/ASS 解析、fileImporter 导入、主/次双字幕、字幕颜色/背景/粗体样式、字号/位置设置） |
| `MpvInline` / `MpvKernel` / `MpvPlayerActivity` | MPV 内联/内核选择/播放页 | 🟡 内核选择已做（AVPlayer/VLC） |
| `PipButton` / `PipBadgeOverlay` | 画中画按钮与徽章浮层 | ✅ 系统原生 PiP + 播放页独立画中画按钮 + 小窗徽章视图（MiniPlayerView/PipBadgeOverlay） |
| `ProgressOverlay` | 进度浮层 | ✅ 播放页可开关的迷你进度条浮层（ProgressOverlayView） |
| `DetailAuto` / `DetailPage` | 进详情页自动播放（`detail_autoplay`、`detail_pull_play`） | ✅ 自动播放已做（设置可开）；下滑小窗逻辑与 MiniPlayerView 已做（详情页下拉手势触发） |
| `DoubanHot` | 豆瓣热榜 | ✅ 榜单 HTML 解析 + 搜索（首页 🔥 入口） |
| `TmdbCover` | TMDB 封面（`arcane_tmdb_cover`） | ✅ TMDB 配置 + 在线搜索/详情（Bearer/v3）+ 详情页匹配面板（TmdbMatchView）应用封面与简介 + 标题评分 + 详情页海报池：固定/随机/轮播三种展示方式、最多 20 张（无字优先、有字补齐、评分降序、去重）、每 8 秒轮播（代次令牌 + 最小翻页间隔守卫单链计时）、`/movie/{id}/images` 在线拉取并本地缓存（最多 300 条） |
| `DownloadCenter` | 下载中心（`arcane_downloads`，954 KB 类） | ✅ 队列下载/暂停继续/进度/移除/仅Wi-Fi开关/详情页入队/下载完成内置播放（LocalPlayerView）/下载完成本地通知（UNUserNotificationCenter，权限开关） |
| `MediaLibrary` / `MediaLibraryPosterFill` | 媒体库与海报填充 | ✅ 媒体库页（收藏+历史去重聚合、按站源/年份/类型分组） |
| `PosterMode` / `PosterPetal` / `PosterCaptionFix` / `HeroHeight` / `HeroText` | 海报模式、海报花瓣、标题修复、首页高度与文字 | ✅ 3 种海报样式 + 标题截断 + Hero 轮播/高度可调 |
| `PureSwipe` | 纯滑动选集（`pure_swipe_episodes`） | ✅ 播放页左右滑动切集 + 上一集/下一集菜单 + 开关（PureSwipeTools） |
| `PreloadSettings` / `ImageGuard` | 预加载设置（`preload_master`）、图片保护 | ✅ 预加载开关 + 下一集 range 预热（PreloadTools FIFO）+ 图片保护（ImageGuard scheme 校验，接入 PosterImage） |
| `ThemeUtil` / `AnimStyle` / `NavFade` / `ExitSmooth` | 主题、动画样式、导航淡入淡出、平滑退出 | ✅ 4 套主题 + 播放进出场动画样式 + 导航淡入淡出强度（作用于根视图）+ 平滑退出开关 |
| `BadgeSeed` / `BadgeEdit` / `BadgeLabel` / `BadgeMod` | 徽章系统（种子、编辑、标签） | ✅ 7 个内置徽章规则 + 自定义添加/删除/恢复默认 + 影片卡片叠加 |
| `AppCustom` | 自定义应用名/图标 | ✅ 自定义应用显示名（图标名系统限制） |
| `SiteDelete` | 长按删除站点（`arcane_site_delete`） | ✅ 站点管理页删除按钮/左滑删除；删除名单按订阅隔离持久化（`SubscriptionHiddenSites`）；恢复全部只清当前订阅；更新该订阅成功后删掉的站点回来（未更新的订阅保持隐藏，beta135）；旧版全局名单自动迁移；确认文案写明更新后会回来；首页站点胶囊长按弹浅灰磨砂确认窗（`FrostedConfirmDialog`），站点管理页恢复确认同款 |
| `LiveBatch` | 直播批量管理 | ✅ 批量导入（名称,地址/纯地址、去重、合并） |
| `PythonBatch` / `PyDirImport` / `PyImportActivity` | Python 源批量/目录导入 | ✅ 批量 .py 文件导入、源名去前缀、去重与内容校验（运行需 Python 运行时） |
| `BrowseActivity` / `Changelog` / `KeyControl` / `ModPrefs` / `AppCustom` | 浏览页、更新日志、按键控制、mod 偏好、自定义应用名 | ✅ Changelog + AppCustom + ModPrefs 设置页 + KeyControl 跳转/音量步长逻辑 |

## 三、iOS 现状摘要（2026-12-17）

- 已构建通过并产出 IPA：`49973915201`（32.5 MB，含 VLC）。本地断言：42 解析 + 15 网络集成 + 9 JS 桥。
- 已实现：订阅解析（TVBox/FongMi JSON + base64 + header）、HTTP JSON/XML 采集源（分类/列表/搜索/详情/选集）、直播 M3U/TXT、AVPlayer 原生控制（进度/字幕/音轨/AirPlay/画中画）、VLC 后备内核、倍速、续播、观看历史、收藏、站点开关、JS 桥（NodeMobile + /msg + /rpc）。
- 主要缺口：上面标 🟡/⬜ 的项。优先顺序建议：播放页字幕/音轨/线路菜单 → 选集列表与精确搜索 → 换线跟随 → 观看活动/追剧 → 主题与徽章 → 下载中心 → csp_ 路由 → Python 运行时。


## 四、弹幕（PlaybackDanmakuKt / DanmakuColorSettingsKt）

- ✅ 已实现：B 站 XML（<d p> 全字段）与 JSON 数组弹幕解析、活动弹幕筛选与进度、Canvas 弹幕叠加层（滚动/顶部/底部，按 AVPlayer 播放时间驱动）、播放页菜单「弹幕开关 / 加载弹幕…（粘贴 XML/JSON）」、设置页弹幕不透明度/滚动时长/字号缩放。
- ✅ 在线弹幕拉取：设置页可配置弹幕 API 模板地址（`{name}` 片名自动 URL 编码、`{episode}` 集号），播放页菜单「从弹幕 API 加载」一键拉取并解析 XML/JSON，顶部提示条反馈结果。
