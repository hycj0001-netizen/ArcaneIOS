# M3 调研：APK 内嵌的 Node / TVBox JS 宿主（为 iOS 跑 csp_ 源做准备）

来源：`Arcane mod_1.0.60beta107.apk` 的 `assets/node/payload.json`（12 个文件），
已解出到工作区 `reference_apk_payload/` 供阅读（不随 iOS App 打包）。

## payload 清单

| 文件 | 大小 | 说明 |
|---|---:|---|
| `host.js` | 61 B | 入口：`require('./android-bootstrap.js'); require('./mac-host.js');` |
| `android-bootstrap.js` | 342 B | 劫持 `Module._load`，在首次加载 `./bt/server.js` 时挂上 `android-playback.js` |
| `android-playback.js` | 942 B | 把 `__ntPlayback` 查询参数转成 Android 播放头 `x-catpaw-playback-id` 请求头 |
| `mac-host.js` | 87 KB / 1713 行 | 播放引擎宿主（“CatPaw 播放器 —— Node 引擎宿主脚本”），复用 macOS 版实现 |
| `bt/server.js` + `bt/vendor.cjs` + `bt/thunder.cjs` | 16 KB + 739 KB + 55 KB | BitTorrent / 迅雷传输层，本地 HTTP 服务 |
| `tvbox_js/host.js` | 14 KB / 301 行 | TVBox JS 爬虫会话宿主：按源维护 Worker、缓存目录 `js_cache`、token 鉴权、弹幕会话租约 |
| `tvbox_js/worker.js` / `modern.js` / `network.js` / `io_worker.js` | 21 KB / 22 KB / 3.4 KB / 652 B | Worker 内运行爬虫 SDK、网络与 IO 桥 |
| 另：`assets/node/tvbox_js/lib/` | — | `cat.js`、`cheerio.min.js`、`crypto-js.js`、`gbk.js`、`similarity.js`，取自 FongMi/TV（GPL-3.0，保留 LICENSE.fongmi） |

`assets/node/PROVENANCE.json` 注明基线与版本：`ApplePLayer macOS current NativeProtectedRuntime.load(node)`、Node `22.20.0`；
Android 侧只加了 loopback 弹幕 URI → 播放头这一处适配（即 `android-playback.js`）。

## mac-host.js 用到的 Node 能力（决定了 iOS 侧不能只用 JavaScriptCore）

- `async_hooks`（AsyncLocalStorage：播放生命周期 `catpaw.playbackLifetime`、代理网络计量）
- `http` / `https` 的 `Server.prototype.emit`、`ServerResponse.prototype` 补丁：本地回环 HTTP 服务
  - `/__catpaw/playback/open`、`/__catpaw/playback/release`
  - `/__catpaw/proxy-network`
  - `/__catpaw/hevc-vod/...`（HEVC VOD 分段重封装，单段上限 32 MB）
  - `/__catpaw/hls/configure`、`/__catpaw/hls/media/<token>/root.m3u8`（HLS 广告过滤 + 清单改写，manifest 经 `Symbol.for('catpaw.hlsAdblock')` 处理）
- `crypto`、`zlib`、`fs`、`path`、`worker_threads`、`diagnostics_channel`

### 关键发现：mac-host.js 本身就为 nodejs-mobile 内嵌写过适配（1222-1305 行）

- 注释原文：“iOS 内嵌 node（nodejs-mobile）会把 stdout 吞进内部 channel 拿不到，因此当注入了 `CATPAW_DART_MSG_PORT` 时，额外将端口 POST 给 Dart /msg server…… Dart 端解析 `{"action":"catpawPort"}` 即可发现端口”
- `_isEmbeddedNode = CATPAW_DART_MSG_PORT > 0 && !CATPAW_APP_PID`：内嵌模式下拦截 `process.exit()`（避免终止整个 App / 与 Flutter 排版并发崩溃）。
- 启动契约：`node host.js <packageDir>`（`process.argv[2]`），packageDir 下需有 `index.js`、`index.config.js`、`ABC.db.json` 数据库；宿主会注入 `catServerFactory / catDartServerPort / DB_NAME` 全局变量并调用 `engine.start(config)`。
- 相关环境变量：`CATPAW_DART_MSG_PORT`（Swift 端 /msg 本地服务的端口）、`CATPAW_CONTROL_DIR`、`CATPAW_JS_CACHE_DIR`、`CATPAW_LOCAL_SOURCES_DIR`。
- 结论：iOS 的 M3 不需要重写宿主，直接把 `payload.json` 还原成 nodejs-project + nodejs-mobile，再在 Swift 侧实现一个 /msg 本地服务与端口上报接收即可。

## 已完成的前置工作

- `Scripts/prepare_node_payload.py`：从 APK 还原 `Resources/nodejs-project/`（12 个脚本 + `tvbox_js/lib` 7 个文件 + 许可证 + main.js），并用 `PROVENANCE.json` 校验 sha256：**12/12 通过**，共约 2.4 MB。
- `project.yml`：以 folder reference（`type: folder`、`buildPhase: resources`）把 `nodejs-project` 整体打进 App bundle。
- 用本机 Node 26.13 加载 `main.js`：正常进入 mac-host.js 的参数校验（输出 `[host] 缺少参数：node host.js <packageDir>`），证明还原后的脚本链可加载。

## nodejs-mobile iOS 二进制集成（已写进工程）

- 官方 release **v18.20.4** 的 `nodejs-mobile-v18.20.4-ios.zip`（49.1 MB）内含 `NodeMobile.xcframework`：
  - `ios-arm64`（device，52.4 MB 动态库）与 `ios-arm64_x86_64-simulator`；`NodeMobile.h` 仅导出 `int node_start(int argc, char *argv[])`；Mach-O filetype=6（dylib，需 Embed & Sign）。
  - 下载与解压由 CI 的 `Fetch NodeMobile.xcframework` 步骤完成（`curl` + `unzip 'NodeMobile.xcframework/*' -d Vendor`）；本地放 `Vendor/nodejs-mobile-v18.20.4-ios.zip` 也可，`Vendor/` 已进 .gitignore。
- `Sources/Node/NodeRunner.{h,mm}`：按官方样例实现的 ObjC++ 桥（连续内存 argv → `node_start`），通过 bridging header `Sources/Node/ArcaneIOS-Bridging-Header.h` 暴露给 Swift。
- `project.yml`：`dependencies: framework: Vendor/NodeMobile.xcframework (embed + codeSign)`、`SWIFT_OBJC_BRIDGING_HEADER`、`ENABLE_BITCODE: NO`。
- `Sources/Services/NodeHost.swift`：把 bundle 内 `nodejs-project` 复制到可写的 `Application Support/nodejs-project`，设置 `CATPAW_JS_CACHE_DIR`（Caches/js_cache），在名为 `arcane-node`、栈 4 MB 的后台线程调用 `NodeRunner.startEngine(withArguments: [node, main.js, engineDir])`；引擎包不存在（`engine/index.js` 缺失）时给出明确状态而不是空转；全程只启动一次。
- 注意：Node 18（nodejs-mobile v18.20.4）与原包 Android 的 Node 22.20.0 存在版本差；若 mac-host.js 用到 22 才有的 API，需要换用社区维护的 NodeMobile v22 xcframework（第三个搜索结果显示已有 v22.23.2 的产物）或降级脚本特性，等 CI 首次实测。

## 对 iOS 的结论

1. 这套宿主依赖 Node 22 的真实模块与 `worker_threads`，**JavaScriptCore 走不通**，必须嵌入真正的 Node 运行时。
2. 候选方案：`nodejs-mobile`（Node for iOS，提供 iOS 静态库/XCframework 与 `node_start` 等 C 接口）；
   把 `payload.json` 展开成 `nodejs-project/` 作为 bundle 资源，Swift 侧启动 Node 线程，再按 `tvbox_js/host.js` 的 HTTP 契约（token 鉴权 + 本地端口）从 Swift 调用 `init / homeVideo / categoryContent / detailContent / searchContent / playerContent`。
3. 原版 `tvbox_js/lib` 的 GPL-3.0 代码随包分发时要保留 LICENSE.fongmi 与声明。
4. 工作量评估：Node 集成与 XcodeGen 配置（SPM/CocoaPods/XCFramework 三选一）约 3-5 天；宿主 HTTP 契约桥接与 csp_ 源冒烟约 1-2 周；
   弹幕、hevc-vod、hls-adblock 属于增强项，可最后接。
5. 与 M2 的关系：Android 的 libmpv 负责部分解码，iOS 侧 M2 选型仍是 KSPlayer / VLCKit / libmpv-darwin-build 三选一，与本篇的 Node 宿主互不阻塞。

## 后续动作（M3 开工时）

- [x] 从 payload.json 还原 `Resources/nodejs-project/`（已做，见上）
- [x] 选定 nodejs-mobile 版本（官方 v18.20.4，xcframework）并写启动封装 `NodeHost.swift` / `NodeRunner.{h,mm}`（argv=[node, main.js, packageDir]）
- [ ] Swift 端实现 /msg 本地服务（接收 catpawPort、toast、getPlayInfo 等）与引擎包（index.js/index.config.js）的获取/放置到可写目录（`engine/` 目录已预留）
- [ ] 在 macOS CI 首次实测 NodeMobile 链接/嵌入与启动日志（Node 18 跑 mac-host.js 的兼容性）
- [ ] 实现 `tvbox_js/host.js` 的最小 HTTP 契约客户端 `JsSpiderClient.swift`
- [ ] Site `type=3` / `api=csp_xxx` 路由到 JsSpiderClient；保留 CMS 源路径
- [ ] 本地回环端口白名单与 token 校验（防止其它 App 访问本地服务）
