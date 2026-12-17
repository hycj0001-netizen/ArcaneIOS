import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("首页")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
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
            if !appState.categories.isEmpty {
                categoryStrip
            }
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
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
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
                if let site = appState.activeSite, !site.isCms {
                    Text("当前选中站点「\(site.name)」是爬虫源（\(site.api)）。iOS 版先支持 HTTP JSON/XML 采集类站点，JS/PY 爬虫运行时在 M3 接入。可以点下面的可用站点切换：")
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 14) {
                ForEach(appState.videos) { video in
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
    }
}

struct LiveView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationStack {
            if let cfg = appState.config, !cfg.lives.isEmpty {
                List(cfg.lives) { live in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(live.name).font(.subheadline)
                        if !live.group.isEmpty {
                            Text(live.group).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle("直播")
                .safeAreaInset(edge: .bottom) {
                    Text("直播流播放将在 M3 接入（当前仅展示订阅内的直播源列表）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "tv")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("直播")
                        .font(.headline)
                    Text("添加订阅后显示直播频道")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("直播")
            }
        }
    }
}
