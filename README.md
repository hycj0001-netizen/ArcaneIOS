# ArcaneIOS — Arcane mod 1.0.60beta107 的 iOS 重写版

用 SwiftUI 复刻 `Arcane mod 1.0.60beta107`（原包 `com.arcane.android.betamod2`）的界面与功能。
Android 原包是 Jetpack Compose + Media3/MPV + Node + Chaquopy Python 的 FongMi 系原生应用，
APK 无法机械转成 IPA，因此这里逐模块用 iOS 原生实现等价功能。

## 当前进度

- [x] M0 工程骨架：XcodeGen 工程、SwiftUI 四 Tab 骨架、订阅增删（本地持久化）、App 图标
- [x] GitHub Actions（macos-15 runner）自动归档并产出未签名 `ArcaneIOS-unsigned.ipa`
- [x] M1 订阅配置解析：TVBox / FongMi JSON（sites / lives / parses / flags / spider / wallpaper / notice）与 base64 包装
- [x] M1 站点模型对齐 FongMi `Site` 字段：key、name、api、type、ext、jar、playUrl、searchable、quickSearch、hide、indexs、style
- [x] M1 HTTP 采集客户端：`ac=list` 分类、`ac=videolist` 列表/搜索/详情（`ids=`），JSON 与 XML 两种响应
- [x] M1 首页：「最新」+ 分类横条 + 站点横条 + 视频网格 + 分页「加载更多」+ 下拉刷新（只支持按分类查询的源自动退回第一分类）
- [x] M1 搜索：多站聚合并发搜索（最多 8 个可搜索 CMS 站点）
- [x] M1 详情页：海报/元数据/简介/多播放源切换/选集网格
- [x] M1 播放：AVPlayer（HLS / MP4）+ 失败提示 + 后台音频；明文 HTTP 已在 ATS 放行
- [x] M1 播放增强：倍速菜单（0.75x~2x）、每 2 秒记住进度并按播放地址续播（片尾自动从头）
- [x] M1 观看历史：最近 100 条，持久化到 UserDefaults，支持左滑删除与直接续播
- [x] 收藏：详情页星标，我的收藏列表（持久化、左滑删除、回到详情）
- [x] 站点管理：每个站点的开关（至少保留 1 个），显示「采集 / 爬虫」类型标签，关闭当前站点时自动切到下一个
- [x] 直播：M3U（#EXTINF / group-title / tvg-logo）与 TXT（`分组,#genre#`、多源取第一个、去重）解析；直播源横条、按分组展示频道、点击用 AVPlayer 播放
- [x] 冒烟测试：`Tests/parser_smoke`（42 项断言：配置解析、base64、header、play_url 解析、HTML 清理、XML 解析、URL 拼参、直播 TXT/M3U），Windows 上已用 Swift 6.4.4 工具链实际编译运行通过
- [x] 端到端集成测试：`Tests/cms_client_smoke` + `Tests/mock_cms_server.py`（15 项断言：对本机模拟采集服务的 JSON/XML 分类、分页列表、搜索、详情与 HTTP 404/500 错误映射，真实走 URLSession），Windows 上已实际编译运行通过，并纳入 CI
- [x] 调研文档：`Docs/M3-tvbox-js-runtime-notes.md`（APK 内 Node payload 结构、mac-host.js 依赖的 Node 能力、iOS 侧 M3 走 nodejs-mobile 的结论）
- [x] iOS 16 兼容性修正：`.topBarTrailing` 改为 `.navigationBarTrailing`，移除 iOS 16 不确定的 Section footer 写法
- [x] M1 播放控制层：改用 `AVPlayerViewController` 原生控制（进度条拖动、字幕/音轨、AirPlay、全屏、画中画），叠加自定义底部选集条与倍速菜单；详情页按所选播放源传入剧集；播放页切集自动记入历史
- [x] M2 解码增强：接入 MobileVLCKit 3.7.5（libvlc，LGPL）作为万能解码后备内核——`VLCPlayerController`/`VLCPlayerView`/`PlaybackEngine`（auto 按后缀选择：m3u8/mp4/mov 走 AVPlayer，其余走 VLC），我的页可切默认内核；Podfile + CI `pod install` + 关闭脚本沙箱（修复 CocoaPods embed rsync 被拒）；M2 构建产出 32.5 MB IPA（含 VLC）
- [x] M3 预备：还原原包 Node 宿主脚本到 `Resources/nodejs-project/`（sha256 校验 12/12）、集成 nodejs-mobile v18.20.4 xcframework（NodeRunner ObjC++ 桥 + NodeHost 启动封装）、M3 调研文档
- [x] M3 桥接：`JSBridge`（对 `tvbox_js/host.js` 的 `/rpc` 契约：init/homeVideo/homeVod/categoryContent/detailContent/searchContent/playerContent，token 鉴权、HTTP 500 `{error}` 透传）+ `JSMessageServer`（Network.framework 本地 `/msg` 服务，接收 `catpawPort`/`catpawJsPort` 上报并 attach 到 JSBridge，经 `CATPAW_DART_MSG_PORT` 注入 Node）；9 项真实 HTTP 冒烟断言通过并纳入 CI
- [ ] M3 余项：把 csp_ 源路由进 JSBridge（需 Node 运行时实测）、引擎包（index.js/index.config.js）安装流程、Python 运行时、弹幕、多仓、直播 JSON 源
- [x] 线路徽章包（对应 APK `assets/badge-builtin` / `BadgeSeed` / `MediaBadgeStore`）：从 APK 还原 5 套离线包 Gold（默认第一）、Obsidian（第二）、Glow Bar、Elite、VoidXO Tinted，共 655 条规则 + 655 个本地图标；`BadgePackMatcher` 正则匹配、显式分辨率防误标（720P 不被 4K 规则误标、多分辨率并存宁缺勿错）、分辨率>HDR>其余排序、最多两条；大小默认 60%（30%~100% 可调）；`BadgePackSettingsView` 可切换启用的包、修改每个包的订阅地址并重新下载（失败保留原规则）、恢复内置离线规则；详情页线路选择器接入 `LineBadgePackView`（图标徽章 + 文字兜底）；`Scripts/prepare_badge_packs.py` 可重复还原；+20 断言（总计 387）
- [x] 详情页海报池（对应 TMDB 设置 / beta18/51~53/56~58）：`PosterDisplayMode` 固定 / 随机 / 轮播三种展示方式（默认固定，TMDB 设置页可切）；`PosterPool` 解析 `images.posters` 并按「无字优先、有字补齐、评分降序、按 file_path 去重、最多 20 张」组池；`PosterCarouselGuard` 用代次令牌 + 8 秒最小翻页间隔守卫保证单链计时；`TmdbClient.posterPool(id:)` 在线拉取 `/movie/{id}/images`；本地按站点+视频缓存海报池（最多 300 条）下次进详情恢复；详情页头部按模式取图；+14 断言（总计 401）
- [x] 重播按钮 + 站点删除名单按订阅隔离（对应 beta133 / beta135）：播放页选集条左侧加「重播」胶囊（与选集同款样式，AVPlayer 与 VLC 都 seek 到 0 后自动播放、当前倍速保持、清掉当前集续播进度；画中画小窗里不出现）；`SubscriptionHiddenSites` 按订阅保存被删站点 key（`arcane.siteDeletedBySub.v1`，旧版全局名单自动迁移到当前订阅）；更新当前订阅（下拉刷新/重新加载）成功后只清该订阅的隐藏名单、其它订阅保持隐藏；手动恢复只清当前订阅；移除订阅时清理对应名单；站点管理页说明文案写明更新订阅后会回来；+8 断言（总计 409）
- [x] 首页长按删除站点 + 浅灰磨砂确认弹窗（对应 beta104 / beta134）：`HomeView` 站点胶囊长按（受「允许删除站点」开关与当前订阅守卫控制）弹出 `FrostedConfirmDialog`（浅灰底 + 细白边 + 圆角，取消灰钮、删除/恢复蓝钮白字）；新增可复用 `.frostedConfirm(...)` 视图修饰器，站点管理页「恢复全部已删除站点」确认弹窗也统一用它；确认文案写明更新订阅后会回来、其它订阅不受影响；`SiteDeleteGuard` 守卫与文案为纯逻辑；+2 断言（总计 411）
- [x] 真机反馈修复 · JS 源与 Python 源导入（mod parity 43）：从 APK 还原 `assets/js-bootstrap` 为内置 JS 引擎引导包（`Resources/nodejs-project/engine/index.js + index.config.js`，`Scripts/prepare_node_payload.py` 一并还原；`NodeHost` 在旧的 Application Support 目录缺 engine 时自动补齐）；订阅里有 JS 源时自动启动 Node；`JSBridge` 按真实 `tvbox_js/host.js + worker.js` 契约修正（短名 method `init/home/category/detail/search/play`，init 的初始化参数走顶层 `extend`，search 带 page，play 带 `[]` 与 vipFlags，identity=`key|api`）；`TVBoxSite` 区分 TVBox JS 源（type=3 且 api 去掉 ?/# 后以 `.js` 结尾）、FongMi Python 源（`.py`）与 Android JAR 爬虫（`csp_` 类名），仅 JS 源路由到 Node，其余给出真实原因；Python 源导入修复：文件选择器改用任意文件后按 `.py` 过滤、安全作用域返回值不再作为硬门槛、UTF-8/GB18030 解码、导入结果落盘 `Application Support/ArcanePythonSources/` 并在重进页面时恢复、删除/清空同步、失败逐条提示；+7 断言（总计 418）+ JS 桥 17 条更新并通过；本地用真实 `tvbox_js/host.js` 在 Node 上跑通六个 RPC 方法
- [ ] M4 对齐 beta107 mod 行为（MPV 进度同步、长按删除、网盘封面、TMDB）
- [ ] M5 真机回归：与 APK 逐页对照

## 关于 csp_ 爬虫源

原包绝大多数站点是 `type: 3 / api: csp_xxx` 的爬虫源，依赖 Android 端的 libnode.so（Node 22）与 Chaquopy（CPython 3.10）。
iOS 版当前可用的是 HTTP JSON/XML 采集源；爬虫源在 App 内会明确提示需要 M3 运行时，不会静默失败。
后续 M3 的路线是 NodeMobile / JavaScriptCore 承载 drpy/js 源，Python-Apple-support 承载 py 源。

## 构建

本地需要 macOS + Xcode 15+：

```bash
brew install xcodegen
cd ArcaneIOS
xcodegen generate
open ArcaneIOS.xcodeproj
```

云端（GitHub Actions）：仓库根目录包含 `ArcaneIOS/`，push 到 `main` 或在 Actions 页手动触发
`iOS Build`，完成后在 Artifacts 下载 `ArcaneIOS-unsigned-ipa`。

未签名 IPA 在 iPhone 上用 Sideloadly / AltStore / TrollStore 等以个人 Apple ID 重签安装。
之后可在 workflow 里加可选签名步骤（证书 p12 + provisioning profile 放 GitHub Secrets）。

## 目录

- `Sources/ArcaneIOSApp.swift` 入口（配置 AVAudioSession 后台播放）
- `Sources/AppState.swift` 全局状态、订阅持久化、站点/分类/列表/搜索加载
- `Sources/Models/TVBoxModels.swift` TVBox/FongMi 配置模型与解析器
- `Sources/Models/CmsModels.swift` 采集接口模型（分类、剧集、影片）
- `Sources/Services/SubscriptionLoader.swift` 订阅加载（http/https、base64、本地 JSON）
- `Sources/Services/CmsClient.swift` 采集接口网络客户端
- `Sources/Services/CmsParser.swift` 纯解析逻辑 + XML 采集解析器（可独立单测）
- `Sources/Views/` 首页、搜索、详情、播放、我的、组件
- `Sources/Node/NodeRunner.{h,mm}` nodejs-mobile 启动桥（`node_start`，连续内存 argv）
- `Sources/Services/NodeHost.swift` Node 宿主封装（可写目录、环境变量、启动线程）
- `Resources/nodejs-project/` 从 APK 还原的 Node 宿主脚本（folder reference 原样进 bundle）
- `Resources/badge-builtin/` 从 APK 还原的 5 套线路徽章包（`glow.json`、`packs/*.json`、`icons*/` 共 655 个图标、`icon-map.json`），`Scripts/prepare_badge_packs.py` 生成
- `Sources/Models/BadgePackModels.swift` 徽章包数据结构、内置目录（Gold 默认）、匹配引擎（`BadgePackMatcher`）与存储（`BadgePackStore`）
- `Sources/Services/BadgePackService.swift` 订阅地址下载校验与本地缓存；`Sources/Views/BadgePackSettingsView.swift` 徽章包设置页与 `LineBadgePackView`
- `Docs/M3-tvbox-js-runtime-notes.md` Node 宿主调研与集成记录
- `Scripts/prepare_node_payload.py` 从 APK 还原 `Resources/nodejs-project/`
- `Tests/parser_smoke/main.swift` 纯逻辑冒烟测试
- `Tests/run_parser_smoke.ps1` Windows 上编译运行测试
- `Resources/Assets.xcassets` 图标与主题色
- `project.yml` XcodeGen 工程定义
- `.github/workflows/ios.yml` 云端构建

## 本地冒烟测试（Windows）

```powershell
winget install Swift.Toolchain   # 需要 Visual Studio C++ Build Tools 提供 Windows SDK
powershell -ExecutionPolicy Bypass -File Tests\run_parser_smoke.ps1
```
