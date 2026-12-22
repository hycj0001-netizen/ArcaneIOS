import SwiftUI
import Combine

enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}


@MainActor
final class AppState: ObservableObject {
    @Published var subscriptions: [Subscription] = []
    @Published var activeSubscriptionID: UUID?

    @Published var config: TVBoxConfig?
    @Published var activeSiteKey: String?
    @Published var categories: [CmsCategory] = []
    @Published var videos: [CmsVideo] = []
    @Published var configState: LoadState = .idle
    @Published var contentState: LoadState = .idle
    @Published var currentCategoryId: String?
    @Published var currentPage: Int = 1
    @Published var hasMore: Bool = false

    @Published var searchKeyword: String = ""
    @Published var searchResults: [CmsVideo] = []
    @Published var searchState: LoadState = .idle
    @Published var searchHistory: [SearchHistoryEntry] = []
    @Published var pinnedSearchSiteKeys: Set<String> = []
    @Published var searchGridMode: Bool = true

    @Published var history: [WatchHistoryItem] = []

    @Published var liveChannels: [LiveChannel] = []
    @Published var liveState: LoadState = .idle
    @Published var activeLiveName: String?
    /// 用户自建的直播订阅（独立于当前点播订阅的 lives）。
    @Published var liveSubscriptions: [LiveSubscription] = []
    /// EPG 节目单：频道名 → 节目列表。
    @Published var epg: [String: [EpgProgram]] = [:]
    @Published var epgLoading: Bool = false
    @Published var epgError: String?

    @Published var disabledSiteKeys: Set<String> = []
    /// 按订阅隔离的站点删除名单（对应 `SiteDelete` + beta135 更新订阅恢复已删站点）。
    @Published var deletedSitesBySubscription: SubscriptionHiddenSites = SubscriptionHiddenSites()
    /// 当前订阅生效的已删除站点 key（站点管理页用）。
    var deletedSiteKeys: Set<String> {
        deletedSitesBySubscription.hiddenKeys(for: activeSubscriptionID?.uuidString ?? "")
    }
    @Published var favorites: [CmsVideo] = []
    /// 追剧列表（对应「最近追剧 / 追剧模块」）。
    @Published var trackedShows: [TrackedShow] = []
    /// 观看时长记录（key = siteKey|videoId）。
    @Published var watchDurations: [String: WatchDurationRecord] = [:]
    /// 运行日志（最新在前）。
    @Published var logs: [LogEntry] = []
    @Published var trackingRefreshing: Bool = false
    @Published var trackingError: String?

    /// M2：播放内核偏好（auto / native / vlc），对应原 APK 的 EXO/MPV 切换。
    @Published var playbackEngine: PlaybackEngine = .auto

    /// M3：JS 爬虫运行时状态（来自 NodeHost）。
    @Published var jsRuntimeState: NodeHost.State = .idle
    @Published var jsEnginePort: Int = 0
    @Published var jsHostPort: Int = 0

    private let storageKey = "arcane.subscriptions.v1"
    private let activeKey = "arcane.activeSubscription.v1"
    private let historyKey = "arcane.history.v1"
    private let disabledSitesKey = "arcane.disabledSites.v1"
    private let deletedSitesKey = "arcane.siteDeleted.v1"
    private let favoritesKey = "arcane.favorites.v1"
    private let engineKey = "arcane.playbackEngine.v1"
    private let pinnedSearchSitesKey = "arcane.pinnedSearchSites.v1"
    private let searchGridKey = "arcane.searchGridMode.v1"
    private var nodeCancellables: [AnyCancellable] = []

    init() {
        load()
    }

    // MARK: - 便利访问

    var activeSubscription: Subscription? {
        subscriptions.first { $0.id == activeSubscriptionID }
    }

    /// 首页站点列表（对应 FongMi 首页导航，过滤 hide=1 与用户手动关闭的站点）。
    var sites: [TVBoxSite] {
        (config?.sites ?? []).filter { !$0.hide && !disabledSiteKeys.contains($0.key) && !deletedSiteKeys.contains($0.key) }
    }

    /// 订阅内未隐藏站点（站点管理页用）。
    var allSites: [TVBoxSite] {
        (config?.sites ?? []).filter { !$0.hide && !deletedSiteKeys.contains($0.key) }
    }

    /// 站点删除（对应 SiteDelete）：删除后从当前订阅导航中隐藏并记录，可恢复。
    func deleteSite(_ site: TVBoxSite) {
        guard let subID = activeSubscriptionID?.uuidString else { return }
        deletedSitesBySubscription.delete(site.key, for: subID)
        SiteDeleteStore.saveBySubscription(deletedSitesBySubscription)
        SiteDeleteStore.record(key: site.key)
        log("INFO", "已删除站点「\(site.name)」")
        if activeSiteKey == site.key {
            activeSiteKey = nil
            resetContent()
            if let next = sites.first(where: { $0.isCms }) ?? sites.first {
                Task { await selectSite(next) }
            }
        }
    }

    /// 恢复当前订阅的全部已删除站点（不影响其它订阅的名单）。
    func restoreDeletedSites() {
        guard let subID = activeSubscriptionID?.uuidString else { return }
        deletedSitesBySubscription.restoreAll(for: subID)
        SiteDeleteStore.saveBySubscription(deletedSitesBySubscription)
    }

    var activeSite: TVBoxSite? {
        sites.first { $0.key == activeSiteKey }
    }

    func site(for key: String) -> TVBoxSite? {
        sites.first { $0.key == key }
    }

    // MARK: - 持久化

    func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([Subscription].self, from: data) {
            subscriptions = saved
        }
        if let s = UserDefaults.standard.string(forKey: activeKey), let id = UUID(uuidString: s) {
            activeSubscriptionID = id
        }
        if activeSubscriptionID == nil || !subscriptions.contains(where: { $0.id == activeSubscriptionID }) {
            activeSubscriptionID = subscriptions.first?.id
        }
        if let data = UserDefaults.standard.data(forKey: historyKey),
           let saved = try? JSONDecoder().decode([WatchHistoryItem].self, from: data) {
            history = saved
        }
        if let data = UserDefaults.standard.data(forKey: disabledSitesKey),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            disabledSiteKeys = Set(saved)
        }
        if let saved = SiteDeleteStore.loadBySubscription() {
            deletedSitesBySubscription = saved
        } else {
            // 旧版全局删除名单一次性迁移到当前订阅
            deletedSitesBySubscription = SubscriptionHiddenSites.migrated(legacyKeys: SiteDeleteStore.load(), to: activeSubscriptionID?.uuidString)
            SiteDeleteStore.saveBySubscription(deletedSitesBySubscription)
        }
        if let data = UserDefaults.standard.data(forKey: favoritesKey),
           let saved = try? JSONDecoder().decode([CmsVideo].self, from: data) {
            favorites = saved
        }
        if let raw = UserDefaults.standard.string(forKey: engineKey), let e = PlaybackEngine(rawValue: raw) {
            playbackEngine = e
        }
        searchHistory = SearchHistoryStore.load()
        liveSubscriptions = LiveSubscriptionStore.load()
        trackedShows = TrackingStore.load()
        watchDurations = WatchDurationStore.load()
        logs = LogStore.load()
        if let saved = UserDefaults.standard.stringArray(forKey: pinnedSearchSitesKey) {
            pinnedSearchSiteKeys = Set(saved)
        }
        if UserDefaults.standard.object(forKey: searchGridKey) != nil {
            searchGridMode = UserDefaults.standard.bool(forKey: searchGridKey)
        }
        let host = NodeHost.shared
        host.$state.receive(on: RunLoop.main).sink { [weak self] s in self?.jsRuntimeState = s }.store(in: &nodeCancellables)
        host.$enginePort.receive(on: RunLoop.main).sink { [weak self] p in self?.jsEnginePort = p }.store(in: &nodeCancellables)
        host.$jsHostPort.receive(on: RunLoop.main).sink { [weak self] p in self?.jsHostPort = p }.store(in: &nodeCancellables)
        if let sub = activeSubscription {
            Task { await loadConfig(sub) }
        }
    }

    // MARK: - 观看历史

    func recordWatch(video: CmsVideo, episode: CmsEpisode) {
        history.removeAll { $0.episode.url == episode.url }
        history.insert(WatchHistoryItem(video: video, episode: episode, watchedAt: Date()), at: 0)
        // 历史上限取自「界面与功能」设置（50/100/200 条）
        history = HistoryTools.truncate(history, limit: ModPrefs.shared.historyLimit)
        saveHistory()
    }

    func removeHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveHistory()
    }

    /// 清空全部观看历史（对应「删除观看记录 / 清空」）。
    func clearHistory() {
        history = []
        saveHistory()
    }

    /// 清空未收藏的历史记录（收藏中的影片记录保留，对应 `WatchLibraryScreensKt`）。
    func clearUnfavoritedHistory() {
        history = HistoryTools.removingUnfavorited(history, favorites: favorites)
        saveHistory()
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(subscriptions) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        UserDefaults.standard.set(activeSubscriptionID?.uuidString, forKey: activeKey)
    }

    func setPlaybackEngine(_ engine: PlaybackEngine) {
        playbackEngine = engine
        UserDefaults.standard.set(engine.rawValue, forKey: engineKey)
    }

    /// 启动 JS 运行时（NodeMobile + 内置 js-bootstrap 引擎引导包）。
    /// 整个进程生命周期内只启动一次；引擎引导包已随 App 打包，无需用户手动放文件。
    func startJSRuntime() {
        NodeHost.shared.startIfNeeded()
    }

    /// 等待 JS 宿主上报端口（最多给定秒数），每 0.25 秒检查一次；运行时已失败则立即返回。
    @MainActor
    private func waitJSRuntimeReady(timeoutSeconds: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if jsSpiderReady { return true }
            if case .failed = jsRuntimeState { return false }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return false }
        }
        return jsSpiderReady
    }

    /// 解析爬虫源的播放地址（playerContent），返回可直接播放的 url；Python 源走嵌入式 CPython。
    func resolveSpiderPlay(site: TVBoxSite, flag: String, id: String) async throws -> String {
        if PythonSpiderClient.requiresPython(site) {
            let r = try await PythonSpiderClient(site: site).player(flag: flag, id: id)
            return r.url
        }
        let r = try await JSSpiderClient().player(site: site, flag: flag, id: id)
        return r.url
    }

    // MARK: - 站点开关与收藏

    func isSiteEnabled(_ site: TVBoxSite) -> Bool {
        !disabledSiteKeys.contains(site.key)
    }

    func toggleSite(_ site: TVBoxSite) {
        if disabledSiteKeys.contains(site.key) {
            disabledSiteKeys.remove(site.key)
        } else {
            // 当前订阅至少保留一个可用站点
            let enabledCount = allSites.filter { !disabledSiteKeys.contains($0.key) }.count
            guard enabledCount > 1 else { return }
            disabledSiteKeys.insert(site.key)
        }
        if let data = try? JSONEncoder().encode(Array(disabledSiteKeys)) {
            UserDefaults.standard.set(data, forKey: disabledSitesKey)
        }
        if let active = activeSiteKey, disabledSiteKeys.contains(active) {
            activeSiteKey = nil
            resetContent()
            if let next = sites.first(where: { $0.isCms }) ?? sites.first {
                Task { await selectSite(next) }
            }
        }
    }

    func isFavorite(_ video: CmsVideo) -> Bool {
        favorites.contains { $0.siteKey == video.siteKey && $0.id == video.id }
    }

    func toggleFavorite(_ video: CmsVideo) {
        if let idx = favorites.firstIndex(where: { $0.siteKey == video.siteKey && $0.id == video.id }) {
            favorites.remove(at: idx)
        } else {
            favorites.insert(video, at: 0)
        }
        saveFavorites()
    }

    func removeFavorites(at offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        saveFavorites()
    }

    private func saveFavorites() {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: favoritesKey)
        }
    }

    // MARK: - 运行日志

    func log(_ level: String, _ message: String) {
        let entry = LogEntry(level: level, message: message)
        logs = LogTools.adding(entry, to: logs, limit: 500)
        LogStore.save(logs)
    }

    func clearLogs() {
        logs = []
        LogStore.save(logs)
    }

    // MARK: - 观看时长

    /// 累加观看秒数（播放器每秒回调一次，仅在播放中计数）。
    func addWatchDuration(seconds: Double, video: CmsVideo) {
        watchDurations = WatchDurationTools.adding(seconds: seconds, video: video, to: watchDurations)
        WatchDurationStore.save(watchDurations)
    }

    var totalWatchSeconds: Double {
        WatchDurationTools.totalSeconds(watchDurations)
    }

    // MARK: - 追剧（对应「最近追剧」）

    func isTracked(_ video: CmsVideo) -> Bool {
        trackedShows.contains { $0.video.siteKey == video.siteKey && $0.video.id == video.id }
    }

    func toggleTrack(_ video: CmsVideo) {
        if let idx = trackedShows.firstIndex(where: { $0.video.siteKey == video.siteKey && $0.video.id == video.id }) {
            trackedShows.remove(at: idx)
        } else {
            trackedShows.insert(TrackingTools.makeEntry(video: video), at: 0)
        }
        TrackingStore.save(trackedShows)
    }

    func removeTracked(at offsets: IndexSet) {
        trackedShows.remove(atOffsets: offsets)
        TrackingStore.save(trackedShows)
    }

    /// 有更新标记的追剧数量（首页/我的页角标用）。
    var trackedUpdateCount: Int {
        trackedShows.filter { $0.hasUpdate }.count
    }

    /// 刷新追剧列表：逐个重新拉取详情，比较集数与备注，标记有更新。
    func refreshTracking() async {
        guard !trackedShows.isEmpty else { return }
        trackingRefreshing = true
        trackingError = nil
        defer { trackingRefreshing = false }
        let spider = JSSpiderClient()
        var failures = 0
        for i in trackedShows.indices {
            let entry = trackedShows[i]
            guard let site = site(for: entry.video.siteKey) else {
                // 当前订阅里没有该站源：保留条目，跳过
                failures += 1
                continue
            }
            do {
                let latest: CmsVideo
                if site.isSpider {
                    if PythonSpiderClient.requiresPython(site) {
                        latest = try await PythonSpiderClient(site: site).detail(id: entry.video.id)
                    } else {
                        guard jsSpiderReady else { failures += 1; continue }
                        latest = try await spider.detail(site: site, id: entry.video.id)
                    }
                } else if site.isCms {
                    latest = try await CmsClient.detail(site: site, id: entry.video.id)
                } else {
                    failures += 1
                    continue
                }
                // 详情可能异步完成，按 id 重新定位
                if let idx = trackedShows.firstIndex(where: { $0.id == entry.id }) {
                    trackedShows[idx] = TrackingTools.refreshed(entry: trackedShows[idx], latest: latest)
                }
            } catch {
                failures += 1
            }
        }
        TrackingStore.save(trackedShows)
        if failures > 0 {
            trackingError = "有 \(failures) 部作品刷新失败（源站不可用或暂不支持）"
        }
    }

    // MARK: - 订阅管理

    func addSubscription(name: String, url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let sub = Subscription(name: name.isEmpty ? "订阅" : name, url: trimmed)
        subscriptions.append(sub)
        if activeSubscriptionID == nil { activeSubscriptionID = sub.id }
        save()
        if sub.id == activeSubscriptionID {
            Task { await loadConfig(sub) }
        }
    }

    func removeSubscriptions(at offsets: IndexSet) {
        let removed = offsets.map { subscriptions[$0].id }
        subscriptions.remove(atOffsets: offsets)
        for id in removed { deletedSitesBySubscription.removeSubscription(id.uuidString) }
        SiteDeleteStore.saveBySubscription(deletedSitesBySubscription)
        if let active = activeSubscriptionID, removed.contains(active) {
            activeSubscriptionID = subscriptions.first?.id
            config = nil
            resetContent()
            resetSearch()
            resetLive()
            if let sub = activeSubscription {
                Task { await loadConfig(sub) }
            } else {
                configState = .idle
            }
        }
        save()
    }

    func selectSubscription(_ id: UUID) {
        guard activeSubscriptionID != id else { return }
        activeSubscriptionID = id
        save()
        config = nil
        resetContent()
        resetSearch()
        resetLive()
        if let sub = subscriptions.first(where: { $0.id == id }) {
            Task { await loadConfig(sub) }
        }
    }

    /// 更新当前订阅（下拉刷新 / 重新加载）：成功后清掉该订阅的删除名单，删掉的站点回来；未更新的订阅保持隐藏。
    func refreshConfig() {
        guard let sub = activeSubscription else { return }
        Task { await loadConfig(sub, restoreDeletedOnSuccess: true) }
    }

    /// 下拉刷新：重新加载当前站点（分类 + 第一页）。
    func reloadCurrentSite() async {
        if let site = activeSite {
            await selectSite(site)
        } else if let sub = activeSubscription {
            await loadConfig(sub)
        }
    }

    private func resetContent() {
        categories = []
        videos = []
        currentCategoryId = nil
        currentPage = 1
        hasMore = false
        contentState = .idle
    }

    private func resetSearch() {
        searchResults = []
        searchKeyword = ""
        searchState = .idle
    }

    // MARK: - 配置加载

    func loadConfig(_ sub: Subscription, restoreDeletedOnSuccess: Bool = false) async {
        configState = .loading
        do {
            let cfg = try await SubscriptionLoader.load(urlString: sub.url)
            guard activeSubscriptionID == sub.id else { return }
            config = cfg
            configState = .loaded
            // 订阅里有 TVBox JS 源（api 以 .js 结尾）时自动启动内置 Node 引擎，无需手动点启动。
            if cfg.sites.contains(where: { !$0.hide && $0.isJSSource && !deletedSiteKeys.contains($0.key) }) {
                startJSRuntime()
            }
            if restoreDeletedOnSuccess {
                // 更新订阅成功：删掉的站点随更新回来（只清这个订阅的隐藏名单）
                deletedSitesBySubscription.restoreOnUpdate(subscriptionID: sub.id.uuidString)
                SiteDeleteStore.saveBySubscription(deletedSitesBySubscription)
            }
            log("INFO", "已加载订阅「\(sub.name)」：站点 \(cfg.sites.count) 个（采集 \(cfg.cmsCount) / 爬虫 \(cfg.spiderCount)），直播源 \(cfg.lives.count) 个")
            resetLive()
            if let current = activeSiteKey, cfg.sites.contains(where: { $0.key == current && !$0.hide }) {
                if let s = sites.first(where: { $0.key == current }) { await selectSite(s) }
            } else if let first = sites.first(where: { $0.isCms }) ?? sites.first {
                await selectSite(first)
            } else {
                activeSiteKey = nil
                resetContent()
            }
        } catch {
            guard activeSubscriptionID == sub.id else { return }
            let msg = CmsClient.friendly(error)
            configState = .failed(msg)
            log("ERROR", "订阅「\(sub.name)」加载失败：\(msg)")
        }
    }

    // MARK: - 站点 / 分类 / 列表

    /// 爬虫源是否可用（Node 运行时已上报 JS 宿主端口）。
    var jsSpiderReady: Bool { NodeHost.shared.bridge.isReady }

    func selectSite(_ site: TVBoxSite) async {
        activeSiteKey = site.key
        resetContent()
        if site.isSpider {
            // Python 源优先：api 以 .py 结尾，或 csp_ 站点在本地有同名导入的 .py（如 csp_DoubanSearch.py）。
            if PythonSpiderClient.requiresPython(site) {
                contentState = .loading
                do {
                    let py = PythonSpiderClient(site: site)
                    let cats = try await py.categories()
                    guard activeSiteKey == site.key else { return }
                    categories = cats
                    currentCategoryId = cats.first?.id
                    let list = try await py.videos(categoryId: cats.first?.id, page: 1)
                    guard activeSiteKey == site.key else { return }
                    videos = list
                    currentPage = 1
                    hasMore = list.count >= 10
                    contentState = .loaded
                    log("INFO", "Python 源「\(site.name)」加载成功：分类 \(cats.count) 个、首屏 \(list.count) 条")
                } catch {
                    guard activeSiteKey == site.key else { return }
                    let msg = CmsClient.friendly(error)
                    contentState = .failed("Python 源加载失败：\(msg)")
                    log("ERROR", "Python 源「\(site.name)」加载失败：\(msg)")
                }
                return
            }
            // 其余只有 api 以 .js 结尾的才是内置 Node 引擎（tvbox_js）能执行的 TVBox JS 源；
            // csp_xxx 是 Android JAR/DEX 爬虫类名，iOS 版不能直接执行。
            guard site.isJSSource else {
                if site.isJarSpider {
                    let expected = PythonSourceTools.localFileName(forAPI: site.api) ?? "csp_xxx.py"
                    contentState = .failed("「\(site.name)」是 Android JAR 爬虫源（\(site.api.isEmpty ? site.key : site.api)），需要 Android 的 Java 环境，iOS 版不能直接执行。可到「我的 → Python 源导入」导入同名 Python 源（\(expected)）后重试；或改用 HTTP JSON/XML 采集源、api 以 .js 结尾的 TVBox JS 源。")
                } else {
                    contentState = .failed("「\(site.name)」是爬虫源（\(site.api.isEmpty ? site.key : site.api)），当前 iOS 版支持 HTTP JSON/XML 采集源、Python 源与 api 以 .js 结尾的 TVBox JS 源。")
                }
                return
            }
            if !jsSpiderReady {
                startJSRuntime()
                contentState = .loading
                if !(await waitJSRuntimeReady(timeoutSeconds: 15)) {
                    contentState = .failed("「\(site.name)」是 TVBox JS 源，但 JS 运行时尚未就绪（正在启动或启动失败）。请稍后重试，或到「我的 → JS 爬虫运行时」查看状态。")
                    return
                }
            }
            contentState = .loading
            do {
                let spider = JSSpiderClient()
                let cats = try await spider.categories(site: site)
                guard activeSiteKey == site.key else { return }
                categories = cats
                currentCategoryId = cats.first?.id
                let firstTid = cats.first?.id
                let list = try await spider.videos(site: site, categoryId: firstTid, page: 1)
                guard activeSiteKey == site.key else { return }
                videos = list
                currentPage = 1
                hasMore = list.count >= 10
                contentState = .loaded
            } catch {
                guard activeSiteKey == site.key else { return }
                let msg = CmsClient.friendly(error)
                contentState = .failed("爬虫源加载失败：\(msg)")
                log("ERROR", "爬虫源「\(site.name)」加载失败：\(msg)")
            }
            return
        }
        guard site.isCms else {
            contentState = .failed("「\(site.name)」不支持当前运行方式（api=\(site.api)）。当前版本支持 HTTP 采集源与已就绪的 csp_ 爬虫源。")
            return
        }
        contentState = .loading
        do {
            let cats = try await CmsClient.categories(site: site)
            guard activeSiteKey == site.key else { return }
            categories = cats
            // 默认进「最新」（videolist 不带分类参数）；个别只支持按分类查询的源返回空时退回第一分类
            currentCategoryId = nil
            await loadVideos(categoryId: nil, page: 1, append: false)
            if videos.isEmpty, contentState == .loaded, let first = cats.first {
                currentCategoryId = first.id
                await loadVideos(categoryId: first.id, page: 1, append: false)
            }
        } catch {
            guard activeSiteKey == site.key else { return }
            let msg = CmsClient.friendly(error)
            contentState = .failed(msg)
            log("ERROR", "站点「\(site.name)」加载失败：\(msg)")
        }
    }

    func loadVideos(categoryId: String?, page: Int, append: Bool) async {
        guard let site = activeSite else { return }
        if site.isSpider {
            let usePython = PythonSpiderClient.requiresPython(site)
            if !usePython { guard jsSpiderReady else { return } }
            let key = site.key
            if append { contentState = .loading } else { contentState = .loading; videos = [] }
            do {
                let list: [CmsVideo]
                if usePython {
                    list = try await PythonSpiderClient(site: site).videos(categoryId: categoryId, page: page)
                } else {
                    list = try await JSSpiderClient().videos(site: site, categoryId: categoryId, page: page)
                }
                guard activeSiteKey == key else { return }
                if append { videos.append(contentsOf: list) } else { videos = list }
                currentPage = page
                currentCategoryId = categoryId
                hasMore = list.count >= 10
                contentState = .loaded
            } catch {
                guard activeSiteKey == key else { return }
                if append { contentState = .loaded } else { contentState = .failed(CmsClient.friendly(error)) }
            }
            return
        }
        guard site.isCms else { return }
        let key = site.key
        if append {
            // 保持现有列表，底部按钮显示进度
            contentState = .loading
        } else {
            contentState = .loading
            videos = []
        }
        do {
            let list = try await CmsClient.videos(site: site, categoryId: categoryId, page: page)
            guard activeSiteKey == key else { return }
            if append { videos.append(contentsOf: list) } else { videos = list }
            currentPage = page
            currentCategoryId = categoryId
            hasMore = list.count >= 10
            contentState = .loaded
        } catch {
            guard activeSiteKey == key else { return }
            if append {
                contentState = .loaded
            } else {
                contentState = .failed(CmsClient.friendly(error))
            }
        }
    }

    func selectCategory(_ category: CmsCategory) async {
        guard let site = activeSite, site.isCms || site.isSpider else { return }
        resetContent()
        currentCategoryId = category.id
        await loadVideos(categoryId: category.id, page: 1, append: false)
    }

    /// 首页「最新」：不指定分类，拉取源站最新入库。
    func selectLatest() async {
        guard let site = activeSite, site.isCms || site.isSpider else { return }
        resetContent()
        currentCategoryId = nil
        await loadVideos(categoryId: nil, page: 1, append: false)
    }

    // MARK: - 直播

    private func resetLive() {
        liveChannels = []
        liveState = .idle
        activeLiveName = nil
        epg = [:]
        epgLoading = false
        epgError = nil
    }

    // MARK: - 直播订阅管理

    func addLiveSubscription(name: String, url: String) -> String? {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LiveSubscriptionStore.validate(url: u) else {
            return "请输入 HTTP/HTTPS 地址、本地路径或 M3U/TXT 直播文本"
        }
        if liveSubscriptions.contains(where: { $0.url == u }) { return "该直播源已存在" }
        let sub = LiveSubscription(name: name.isEmpty ? "直播源" : name, url: u)
        liveSubscriptions.append(sub)
        LiveSubscriptionStore.save(liveSubscriptions)
        return nil
    }

    func removeLiveSubscription(at offsets: IndexSet) {
        liveSubscriptions.remove(atOffsets: offsets)
        LiveSubscriptionStore.save(liveSubscriptions)
    }

    /// 加载自定义直播订阅（地址或直接粘贴的 M3U/TXT 文本）。
    func loadLiveSubscription(_ sub: LiveSubscription) async {
        let u = sub.url.trimmingCharacters(in: .whitespacesAndNewlines)
        activeLiveName = sub.name
        liveState = .loading
        liveChannels = []
        epg = [:]
        epgError = nil
        if u.hasPrefix("#EXTM3U") || u.contains("#genre#") || u.contains("#EXTINF") {
            let channels = LiveParser.parse(text: u)
            liveChannels = channels
            liveState = channels.isEmpty ? .failed("没有从该直播文本解析出频道") : .loaded
            return
        }
        if u.hasPrefix("/") {
            do {
                let text = try String(contentsOfFile: u, encoding: .utf8)
                let channels = LiveParser.parse(text: text)
                liveChannels = channels
                liveState = channels.isEmpty ? .failed("没有从该直播文件解析出频道") : .loaded
            } catch {
                liveState = .failed("读取本地直播文件失败：\(error.localizedDescription)")
            }
            return
        }
        guard let url = URL(string: u) else {
            liveState = .failed("直播源地址无效：\(sub.url)")
            return
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            req.setValue(CmsClient.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                liveState = .failed("直播源返回 HTTP \(http.statusCode)")
                return
            }
            guard activeLiveName == sub.name else { return }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let channels = LiveParser.parse(text: text)
            if channels.isEmpty {
                liveState = .failed("没有从该直播源解析出频道（当前支持 M3U 与 TXT 格式）")
            } else {
                liveChannels = channels
                liveState = .loaded
            }
        } catch {
            guard activeLiveName == sub.name else { return }
            liveState = .failed(CmsClient.friendly(error))
        }
    }

    /// 加载直播源自带的 EPG（`lives[].epg` 为 XMLTV 地址），解析后缓存到 `epg`。
    func loadEpg(for live: TVBoxLive) async {
        let epgURL = live.epg.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !epgURL.isEmpty, let url = URL(string: epgURL) else {
            epg = [:]
            epgError = nil
            return
        }
        epgLoading = true
        epgError = nil
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 25
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                epgError = "节目单返回 HTTP \(http.statusCode)"
                epgLoading = false
                return
            }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            epg = EpgParser.parse(xmltv: text)
            if epg.isEmpty { epgError = "节目单为空或格式不支持（需要 XMLTV）" }
        } catch {
            epgError = "节目单加载失败：\(CmsClient.friendly(error))"
        }
        epgLoading = false
    }

    func loadLive(_ live: TVBoxLive) async {
        activeLiveName = live.name
        liveState = .loading
        liveChannels = []
        epg = [:]
        epgError = nil
        Task { await loadEpg(for: live) }
        guard let url = URL(string: live.url.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            liveState = .failed("直播源地址无效：\(live.url)")
            return
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            req.setValue(live.ua.isEmpty ? CmsClient.userAgent : live.ua, forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                liveState = .failed("直播源返回 HTTP \(http.statusCode)")
                return
            }
            guard activeLiveName == live.name else { return }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let channels = LiveParser.parse(text: text)
            if channels.isEmpty {
                liveState = .failed("没有从该直播源解析出频道（当前支持 M3U 与 TXT 格式）")
            } else {
                liveChannels = channels
                liveState = .loaded
            }
        } catch {
            guard activeLiveName == live.name else { return }
            liveState = .failed(CmsClient.friendly(error))
        }
    }

    // MARK: - 聚合搜索

    /// 可搜索站源（用于搜索页的站源选择与「@源名」语法）：HTTP 采集源 + 已就绪的 csp_ 爬虫源。
    var searchableSites: [TVBoxSite] {
        sites.filter { ($0.isCms || ($0.isSpider && (jsSpiderReady || PythonSpiderClient.requiresPython($0)))) && $0.searchable }
    }

    /// 搜索：支持 `@源名 关键词`（SiteSearch 只搜指定站源）与 `!关键词`（ExactSearch 精确搜索）。
    func search(_ keyword: String) async {
        let raw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        searchKeyword = raw
        guard !raw.isEmpty else {
            searchResults = []
            searchState = .idle
            return
        }
        let query = SearchQuery.parse(raw)
        guard !query.keyword.isEmpty else {
            searchResults = []
            searchState = .idle
            return
        }
        let allTargets = searchableSites
        let targets: [TVBoxSite]
        if let siteName = query.siteName {
            targets = allTargets.filter { $0.name == siteName || $0.key == siteName }
        } else {
            targets = allTargets
        }
        guard !targets.isEmpty else {
            searchResults = []
            let hasSpider = sites.contains { $0.isSpider && $0.searchable }
            searchState = .failed(query.siteName != nil
                ? "没有名为「\(query.siteName ?? "")」的可搜索站源"
                : (hasSpider ? "当前只有爬虫源，但 JS/Python 运行时尚未就绪（我的 → JS 爬虫运行时 / Python 源导入）" : "当前订阅没有可搜索的站源"))
            return
        }
        searchState = .loading
        searchResults = []
        // 记录搜索历史（去掉修饰符的原始关键词）
        recordSearchHistory(query.raw)
        let limited = Array(targets.prefix(ModPrefs.shared.searchConcurrency))
        var all: [CmsVideo] = []
        let spider = JSSpiderClient()
        await withTaskGroup(of: [CmsVideo].self) { group in
            for site in limited {
                group.addTask {
                    if site.isSpider {
                        if PythonSpiderClient.requiresPython(site) {
                            return (try? await PythonSpiderClient(site: site).videos(categoryId: nil, page: 1, keyword: query.keyword)) ?? []
                        }
                        return (try? await spider.videos(site: site, categoryId: nil, page: 1, keyword: query.keyword)) ?? []
                    }
                    return (try? await CmsClient.search(site: site, keyword: query.keyword)) ?? []
                }
            }
            for await list in group {
                all.append(contentsOf: list)
            }
        }
        guard searchKeyword == raw else { return }
        // 精确搜索：保留片名包含完整关键词的结果（不区分大小写）
        if query.exact {
            let kw = query.keyword.lowercased()
            all = all.filter { $0.name.lowercased().contains(kw) }
        }
        searchResults = all
        searchState = .loaded
    }

    // MARK: - 搜索历史

    func recordSearchHistory(_ keyword: String) {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        var list = searchHistory.filter { $0.keyword != k }
        list.insert(SearchHistoryEntry(keyword: k, date: Date()), at: 0)
        searchHistory = Array(list.prefix(SearchHistoryStore.maxCount))
        SearchHistoryStore.save(searchHistory)
    }

    func removeSearchHistory(_ keyword: String) {
        searchHistory.removeAll { $0.keyword == keyword }
        SearchHistoryStore.save(searchHistory)
    }

    func clearSearchHistory() {
        searchHistory = []
        SearchHistoryStore.save(searchHistory)
    }

    // MARK: - 站源收藏（置顶来源）

    func isSearchSitePinned(_ site: TVBoxSite) -> Bool {
        pinnedSearchSiteKeys.contains(site.key)
    }

    func togglePinnedSearchSite(_ site: TVBoxSite) {
        if pinnedSearchSiteKeys.contains(site.key) {
            pinnedSearchSiteKeys.remove(site.key)
        } else {
            pinnedSearchSiteKeys.insert(site.key)
        }
        UserDefaults.standard.set(Array(pinnedSearchSiteKeys), forKey: pinnedSearchSitesKey)
    }

    /// 置顶来源排在前面，其余保持原顺序。
    var orderedSearchSites: [TVBoxSite] {
        let all = searchableSites
        let pinned = all.filter { pinnedSearchSiteKeys.contains($0.key) }
        let rest = all.filter { !pinnedSearchSiteKeys.contains($0.key) }
        return pinned + rest
    }

    func setSearchGridMode(_ grid: Bool) {
        searchGridMode = grid
        UserDefaults.standard.set(grid, forKey: searchGridKey)
    }

    // MARK: - 备份与恢复

    func makeBackup() -> ArcaneBackup {
        ArcaneBackup(
            subscriptions: subscriptions,
            history: history,
            favorites: favorites,
            disabledSiteKeys: Array(disabledSiteKeys),
            pinnedSearchSites: Array(pinnedSearchSiteKeys),
            searchHistory: searchHistory
        )
    }

    func restore(_ backup: ArcaneBackup) {
        subscriptions = backup.subscriptions
        history = backup.history
        favorites = backup.favorites
        disabledSiteKeys = Set(backup.disabledSiteKeys)
        pinnedSearchSiteKeys = Set(backup.pinnedSearchSites)
        searchHistory = backup.searchHistory
        save()
        if let data = try? JSONEncoder().encode(history) { UserDefaults.standard.set(data, forKey: historyKey) }
        if let data = try? JSONEncoder().encode(favorites) { UserDefaults.standard.set(data, forKey: favoritesKey) }
        if let data = try? JSONEncoder().encode(Array(disabledSiteKeys)) { UserDefaults.standard.set(data, forKey: disabledSitesKey) }
        UserDefaults.standard.set(Array(pinnedSearchSiteKeys), forKey: pinnedSearchSitesKey)
        SearchHistoryStore.save(searchHistory)
        activeSubscriptionID = subscriptions.first?.id
        config = nil
        resetContent()
        resetSearch()
        resetLive()
        if let sub = activeSubscription { Task { await loadConfig(sub) } }
    }
}
