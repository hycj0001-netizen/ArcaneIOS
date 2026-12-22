import SwiftUI

struct MineView: View {
    @EnvironmentObject private var appState: AppState
    @State private var name = ""
    @State private var url = ""
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            List {
                Section("订阅管理") {
                    if appState.subscriptions.isEmpty {
                        Text("还没有订阅").foregroundStyle(.secondary)
                    }
                    ForEach(appState.subscriptions) { sub in
                        Button {
                            appState.selectSubscription(sub.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(sub.name).font(.headline).foregroundStyle(.primary)
                                    Text(sub.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if sub.id == appState.activeSubscriptionID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete(perform: appState.removeSubscriptions)

                    Button {
                        showAdd = true
                    } label: {
                        Label("添加订阅", systemImage: "plus")
                    }
                }

                Section("播放") {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        LabeledContent("观看历史", value: "\(appState.history.count)")
                    }
                    NavigationLink {
                        WatchStatsView()
                    } label: {
                        LabeledContent("观看活动", value: "最近7天 \(WatchStats.compute(from: appState.history).weekCount) 条")
                    }
                    NavigationLink {
                        MediaLibraryView()
                    } label: {
                        LabeledContent("媒体库", value: "\(MediaLibraryTools.merge(favorites: appState.favorites, history: appState.history).count) 部")
                    }
                    NavigationLink {
                        FavoritesView()
                    } label: {
                        LabeledContent("我的收藏", value: "\(appState.favorites.count)")
                    }
                    NavigationLink {
                        TrackingView()
                    } label: {
                        LabeledContent("我的追剧", value: appState.trackedUpdateCount > 0 ? "\(appState.trackedShows.count)（\(appState.trackedUpdateCount) 更新）" : "\(appState.trackedShows.count)")
                    }
                    Picker("默认播放内核", selection: Binding(
                        get: { appState.playbackEngine },
                        set: { appState.setPlaybackEngine($0) }
                    )) {
                        ForEach(PlaybackEngine.allCases) { e in
                            Text(e.displayName).tag(e)
                        }
                    }
                    Text(PlaybackCapabilities.hasVLC
                         ? "已集成 MobileVLCKit：MKV/FLV/TS 等封装自动走 VLC，HLS/MP4 走 AVPlayer。"
                         : "当前构建未集成 MobileVLCKit：仅 AVPlayer 原生 HLS/MP4。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    NavigationLink {
                        ModSettingsView()
                    } label: {
                        LabeledContent("界面与功能", value: "mod 偏好")
                    }
                    NavigationLink {
                        BackupView()
                    } label: {
                        LabeledContent("备份与恢复", value: "JSON")
                    }
                    NavigationLink {
                        DownloadCenterView()
                    } label: {
                        LabeledContent("下载中心", value: "\(DownloadManager.shared.tasks.count) 个任务")
                    }
                    NavigationLink {
                        CacheManagementView()
                    } label: {
                        LabeledContent("缓存管理", value: "图片与临时缓存")
                    }
                    NavigationLink {
                        LogsView()
                    } label: {
                        LabeledContent("运行日志", value: "\(appState.logs.count) 条")
                    }
                    NavigationLink {
                        WebHomeView()
                    } label: {
                        LabeledContent("网页主页", value: "WebView")
                    }
                    NavigationLink {
                        ChangelogView()
                    } label: {
                        LabeledContent("更新日志", value: ChangelogStore.hasNewVersion() ? "有新版本说明" : "1.0.60beta107")
                    }
                    NavigationLink {
                        TmdbSettingsView()
                    } label: {
                        LabeledContent("TMDB 设置", value: TmdbTools.isValid(TmdbStore.load()) ? "已配置" : "未配置")
                    }
                    NavigationLink {
                        WebDavView()
                    } label: {
                        LabeledContent("WebDAV / 局域网", value: WebDavTools.status(config: WebDavStore.load()))
                    }
                    NavigationLink {
                        PythonSourceView()
                    } label: {
                        LabeledContent("Python 源导入", value: "批量 .py")
                    }
                }

                Section("JS 爬虫运行时（M3）") {
                    switch appState.jsRuntimeState {
                    case .idle:
                        Button("启动 JS 运行时") { appState.startJSRuntime() }
                    case .starting:
                        HStack(spacing: 8) { ProgressView(); Text("正在启动…").foregroundStyle(.secondary) }
                    case .running:
                        LabeledContent("状态", value: "运行中")
                        if appState.jsEnginePort > 0 {
                            LabeledContent("引擎端口", value: "\(appState.jsEnginePort)")
                        }
                        if appState.jsHostPort > 0 {
                            LabeledContent("爬虫宿主端口", value: "\(appState.jsHostPort)")
                        }
                    case .failed(let message):
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                    Text("NodeMobile (Node 18.20.4) 与内置 JS 引擎引导包随 App 打包，订阅里有 JS 源（api 以 .js 结尾）时会自动启动。Python 源（api 以 .py 结尾，或 csp_ 站点配同名 .py 导入源，如 csp_DoubanSearch.py）由内置 CPython 3.13 运行。Android JAR 源没有 Java 环境，需用同名 Python 源替代，或换用 HTTP / JS / Python 源。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if appState.config != nil {
                    Section("站点") {
                        NavigationLink {
                            SiteManagementView()
                        } label: {
                            LabeledContent("站点管理", value: "\(appState.sites.count)/\(appState.allSites.count)")
                        }
                    }
                }

                if let cfg = appState.config {
                    Section("当前订阅") {
                        LabeledContent("站点总数", value: "\(cfg.sites.count)")
                        LabeledContent("HTTP 采集源（可用）", value: "\(cfg.cmsCount)")
                        LabeledContent("爬虫源（M3 运行时）", value: "\(cfg.spiderCount)")
                        LabeledContent("直播源", value: "\(cfg.lives.count)")
                        LabeledContent("解析接口", value: "\(cfg.parses.count)")
                        if !cfg.notice.isEmpty {
                            Text(cfg.notice)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if case .failed(let message) = appState.configState {
                    Section("当前订阅") {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        Button("重新加载") { appState.refreshConfig() }
                    }
                } else if case .loading = appState.configState {
                    Section("当前订阅") {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在加载订阅…").foregroundStyle(.secondary)
                        }
                    }
                }

                Section("关于") {
                    LabeledContent("应用", value: "Arcane mod")
                    LabeledContent("版本", value: "1.0.60beta107")
                    LabeledContent("iOS 版", value: "SwiftUI 重写版 M1/M2/M3")
                }
            }
            .navigationTitle("我的")
            .sheet(isPresented: $showAdd) {
                NavigationStack {
                    Form {
                        Section {
                            TextField("名称（可选）", text: $name)
                            TextField("订阅地址 http(s):// 或本地 JSON 路径", text: $url)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Text("支持 TVBox / FongMi 订阅 JSON，以及 base64 包装的配置。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .navigationTitle("添加订阅")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showAdd = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                appState.addSubscription(name: name, url: url)
                                name = ""
                                url = ""
                                showAdd = false
                            }
                            .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
        }
    }
}
