import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var modPrefs: ModPrefs
    @AppStorage("arcane.homeSortOrder") private var sortOrderRaw = HomeSortOrder.source.rawValue
    @AppStorage("arcane.siteDeleteEnabled.v1") private var deleteEnabled = false
    @State private var pendingDeleteSite: TVBoxSite?
    @State private var showDeleteConfirm = false

    private var sortOrder: HomeSortOrder { HomeSortOrder.from(sortOrderRaw) }

    /// 首页展示列表（按排序偏好重排，不改变源站返回顺序本身）。
    private var displayedVideos: [CmsVideo] {
        HomeRecommendTools.sort(appState.videos, by: sortOrder)
    }

    var body: some View {
        NavigationStack {
            content
                .frostedConfirm(
                    isPresented: $showDeleteConfirm,
                    title: SiteDeleteGuard.confirmTitle(siteName: pendingDeleteSite?.name ?? ""),
                    message: SiteDeleteGuard.confirmMessage(),
                    confirmTitle: "删除",
                    onConfirm: {
                        if let site = pendingDeleteSite { appState.deleteSite(site) }
                        pendingDeleteSite = nil
                    },
                    onCancel: {
                        pendingDeleteSite = nil
                    }
                )
                .navigationTitle("首页")
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        NavigationLink {
                            DoubanHotView()
                        } label: {
                            Image(systemName: "flame")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        NavigationLink {
                            SiteSearchView()
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            ForEach(HomeSortOrder.allCases) { order in
                                Button {
                                    sortOrderRaw = order.rawValue
                                } label: {
                                    Text(order.displayName + (order == sortOrder ? " ✓" : ""))
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            appState.refreshConfig()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(appState.configState == .loading)
                    }
                }
        }
    }

    @ViewBuilder private var content: some View {
        switch appState.configState {
        case .idle:
            emptyHint
        case .loading:
            ProgressView("正在加载订阅…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                Text(message)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                if appState.subscriptions.isEmpty {
                    Text("请到「我的 → 订阅管理」添加 TVBox / FongMi 订阅")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Button("重试") { appState.refreshConfig() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            if appState.sites.isEmpty {
                emptyHint
            } else {
                loadedView
            }
        }
    }

    private var emptyHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "play.tv")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("还没有订阅")
                .font(.headline)
            Text("在「我的 → 订阅管理」添加 TVBox / FongMi 订阅地址")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var loadedView: some View {
        VStack(spacing: 0) {
            siteStrip
            categoryStrip
            videoArea
        }
    }

    private var siteStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(appState.sites) { site in
                    Button {
                        Task { await appState.selectSite(site) }
                    } label: {
                        Text(site.name)
                            .font(.subheadline)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(site.key == appState.activeSiteKey ? Color.accentColor.opacity(0.22) : Color(uiColor: .secondarySystemBackground))
                            .foregroundStyle(site.key == appState.activeSiteKey ? Color.accentColor : Color.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onLongPressGesture(minimumDuration: 0.5) {
                        handleSiteLongPress(site)
                    }
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    /// 首页站点胶囊长按 → 浅灰磨砂确认窗；受「允许删除站点」开关控制。
    private func handleSiteLongPress(_ site: TVBoxSite) {
        guard SiteDeleteGuard.canRequestDelete(deleteEnabled: deleteEnabled, hasActiveSubscription: appState.activeSubscriptionID != nil) else { return }
        pendingDeleteSite = site
        showDeleteConfirm = true
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                let latestSelected = appState.currentCategoryId == nil
                Button {
                    Task { await appState.selectLatest() }
                } label: {
                    Text("最新")
                        .font(.footnote)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(latestSelected ? Color.accentColor : Color(uiColor: .secondarySystemBackground))
                        .foregroundStyle(latestSelected ? Color.white : Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                ForEach(appState.categories) { cat in
                    Button {
                        Task { await appState.selectCategory(cat) }
                    } label: {
                        Text(cat.name)
                            .font(.footnote)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(appState.currentCategoryId == cat.id ? Color.accentColor : Color(uiColor: .secondarySystemBackground))
                            .foregroundStyle(appState.currentCategoryId == cat.id ? Color.white : Color.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
        .padding(.bottom, 6)
    }

    @ViewBuilder private var videoArea: some View {
        switch appState.contentState {
        case .failed(let message):
            VStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                if let site = appState.activeSite, !site.isCms && !site.isSpider {
                    Text("当前选中站点「\(site.name)」的 api=\(site.api) 暂不支持。可点下面的可用站点切换：")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    HStack(spacing: 10) {
                        ForEach(Array(appState.sites.filter { $0.isCms }.prefix(4))) { s in
                            Button(s.name) {
                                Task { await appState.selectSite(s) }
                            }
                            .font(.footnote)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loading, .idle:
            if appState.videos.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                videoGrid
            }
        case .loaded:
            if appState.videos.isEmpty {
                Text("该分类暂无内容")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                videoGrid
            }
        }
    }

    private var videoGrid: some View {
        ScrollView {
            homeHero
            homeTrackingStrip
            homeHistoryStrip
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 14) {
                ForEach(displayedVideos) { video in
                    if let site = appState.site(for: video.siteKey) {
                        NavigationLink {
                            DetailView(video: video, site: site)
                        } label: {
                            VideoCard(video: video)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal)

            if appState.hasMore {
                Button {
                    Task {
                        await appState.loadVideos(categoryId: appState.currentCategoryId, page: appState.currentPage + 1, append: true)
                    }
                } label: {
                    if appState.contentState == .loading {
                        ProgressView()
                    } else {
                        Text("加载更多")
                    }
                }
                .padding(.vertical, 16)
            }
        }
        .refreshable {
            await appState.reloadCurrentSite()
        }
    }

    // MARK: - 首页轮播（Hero，对应 HomeScreenKt 轮播内容 / HeroHeight）

    @ViewBuilder private var homeHero: some View {
        let items = Array(displayedVideos.prefix(5))
        if items.count >= 2, let site = appState.activeSite {
            TabView {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    NavigationLink {
                        DetailView(video: item, site: site)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            PosterImage(url: item.pic, height: heroHeight)
                                .frame(maxWidth: .infinity)
                            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name)
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                if !item.remark.isEmpty {
                                    Text(item.remark)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.8))
                                        .lineLimit(1)
                                }
                            }
                            .padding(12)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .frame(height: heroHeight)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }

    private var heroHeight: CGFloat {
        max(140, min(320, 320 * CGFloat(modPrefs.homeHeroHeightPercent / 100.0)))
    }

    // MARK: - 追剧模块（对应 HomeScreenKt 的「最近追剧 / 追剧模块」）

    @ViewBuilder private var homeTrackingStrip: some View {
        if !appState.trackedShows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("最近追剧").font(.subheadline).fontWeight(.semibold)
                    if appState.trackedUpdateCount > 0 {
                        Text("\(appState.trackedUpdateCount)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.red)
                            .clipShape(Capsule())
                    }
                    Spacer()
                    Button {
                        Task { await appState.refreshTracking() }
                    } label: {
                        if appState.trackingRefreshing { ProgressView() } else { Text("检查更新").font(.caption) }
                    }
                    .disabled(appState.trackingRefreshing)
                    NavigationLink("更多") { TrackingView() }
                        .font(.caption)
                }
                .padding(.horizontal, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(appState.trackedShows.prefix(10)) { entry in
                            if let site = appState.site(for: entry.video.siteKey) {
                                NavigationLink {
                                    DetailView(video: entry.video, site: site)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        PosterImage(url: entry.video.pic, width: 96, height: 134)
                                            .overlay(alignment: .topTrailing) {
                                                if entry.hasUpdate {
                                                    Text("更新")
                                                        .font(.caption2.bold())
                                                        .foregroundStyle(.white)
                                                        .padding(.horizontal, 4)
                                                        .padding(.vertical, 1)
                                                        .background(Color.red)
                                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                                        .padding(3)
                                                }
                                            }
                                        Text(entry.video.name)
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .frame(width: 96, alignment: .leading)
                                        Text(TrackingTools.updateSummary(entry))
                                            .font(.caption2)
                                            .foregroundStyle(entry.hasUpdate ? Color.orange : .secondary)
                                            .lineLimit(1)
                                            .frame(width: 96, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
            .padding(.bottom, 10)
        }
    }

    // MARK: - 历史观看横条（对应 HomeScreenKt 的「历史观看」模块）

    @ViewBuilder private var homeHistoryStrip: some View {
        let recent = Array(appState.history.prefix(10))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("历史观看").font(.subheadline).fontWeight(.semibold)
                    Spacer()
                    NavigationLink("更多") { HistoryView() }
                        .font(.caption)
                }
                .padding(.horizontal, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recent) { item in
                            NavigationLink {
                                PlayerView(video: item.video, episode: item.episode)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    PosterImage(url: item.video.pic, width: 96, height: 134)
                                    Text(item.video.name)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .frame(width: 96, alignment: .leading)
                                    Text(item.episode.name)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .frame(width: 96, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
            .padding(.bottom, 10)
        }
    }
}
