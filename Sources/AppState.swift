import SwiftUI

enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

/// 对应 APK 的订阅配置（FongMi / TVBox 风格 JSON）。
struct Subscription: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var url: String
}

/// 观看历史（M1：内存 + UserDefaults JSON 持久化）。
struct WatchHistoryItem: Codable, Identifiable, Hashable {
    let video: CmsVideo
    let episode: CmsEpisode
    let watchedAt: Date
    var id: String { episode.url }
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

    @Published var history: [WatchHistoryItem] = []

    private let storageKey = "arcane.subscriptions.v1"
    private let activeKey = "arcane.activeSubscription.v1"
    private let historyKey = "arcane.history.v1"

    init() {
        load()
    }

    // MARK: - 便利访问

    var activeSubscription: Subscription? {
        subscriptions.first { $0.id == activeSubscriptionID }
    }

    /// 首页站点列表（对应 FongMi 首页导航，过滤 hide=1）。
    var sites: [TVBoxSite] {
        (config?.sites ?? []).filter { !$0.hide }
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
        if let sub = activeSubscription {
            Task { await loadConfig(sub) }
        }
    }

    // MARK: - 观看历史

    func recordWatch(video: CmsVideo, episode: CmsEpisode) {
        history.removeAll { $0.episode.url == episode.url }
        history.insert(WatchHistoryItem(video: video, episode: episode, watchedAt: Date()), at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    func removeHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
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
        if let active = activeSubscriptionID, removed.contains(active) {
            activeSubscriptionID = subscriptions.first?.id
            config = nil
            resetContent()
            resetSearch()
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
        if let sub = subscriptions.first(where: { $0.id == id }) {
            Task { await loadConfig(sub) }
        }
    }

    func refreshConfig() {
        guard let sub = activeSubscription else { return }
        Task { await loadConfig(sub) }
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

    func loadConfig(_ sub: Subscription) async {
        configState = .loading
        do {
            let cfg = try await SubscriptionLoader.load(urlString: sub.url)
            guard activeSubscriptionID == sub.id else { return }
            config = cfg
            configState = .loaded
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
            configState = .failed(CmsClient.friendly(error))
        }
    }

    // MARK: - 站点 / 分类 / 列表

    func selectSite(_ site: TVBoxSite) async {
        activeSiteKey = site.key
        resetContent()
        guard site.isCms else {
            contentState = .failed("「\(site.name)」是 csp_ 爬虫源（\(site.api.isEmpty ? "无 HTTP 采集接口" : site.api)），需要 JS/PY 运行时，M3 阶段接入。当前版本可直接使用 HTTP JSON/XML 采集源。")
            return
        }
        contentState = .loading
        do {
            let cats = try await CmsClient.categories(site: site)
            guard activeSiteKey == site.key else { return }
            categories = cats
            if let first = cats.first {
                currentCategoryId = first.id
                await loadVideos(categoryId: first.id, page: 1, append: false)
            } else {
                await loadVideos(categoryId: nil, page: 1, append: false)
            }
        } catch {
            guard activeSiteKey == site.key else { return }
            contentState = .failed(CmsClient.friendly(error))
        }
    }

    func loadVideos(categoryId: String?, page: Int, append: Bool) async {
        guard let site = activeSite, site.isCms else { return }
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
        guard activeSite?.isCms == true else { return }
        resetContent()
        currentCategoryId = category.id
        await loadVideos(categoryId: category.id, page: 1, append: false)
    }

    // MARK: - 聚合搜索

    func search(_ keyword: String) async {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        searchKeyword = kw
        guard !kw.isEmpty else {
            searchResults = []
            searchState = .idle
            return
        }
        let targets = sites.filter { $0.isCms && $0.searchable }
        guard !targets.isEmpty else {
            searchResults = []
            searchState = .failed("当前订阅没有可用的 HTTP 采集站点（csp_ 爬虫源需要 M3 运行时）")
            return
        }
        searchState = .loading
        searchResults = []
        let limited = Array(targets.prefix(8))
        var all: [CmsVideo] = []
        await withTaskGroup(of: [CmsVideo].self) { group in
            for site in limited {
                group.addTask {
                    (try? await CmsClient.search(site: site, keyword: kw)) ?? []
                }
            }
            for await list in group {
                all.append(contentsOf: list)
            }
        }
        guard searchKeyword == kw else { return }
        searchResults = all
        searchState = .loaded
    }
}
