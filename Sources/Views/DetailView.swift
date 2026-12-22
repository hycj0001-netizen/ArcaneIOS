import SwiftUI

struct DetailView: View {
    let video: CmsVideo
    let site: TVBoxSite

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var modPrefs: ModPrefs
    @EnvironmentObject private var downloads: DownloadManager
    @State private var detail: CmsVideo?
    @State private var loading = false
    @State private var errorText: String?
    @State private var sourceIndex = 0
    @State private var introExpanded = false
    @State private var episodeOrder: EpisodeOrder = .ascending
    @State private var simplifiedNames = false
    @State private var jumpTarget = ""
    @State private var jumpError: String?
    @State private var activeEpisode: CmsEpisode?
    @State private var autoPlayed = false
    @State private var playerVideo: CmsVideo?
    @State private var showPlayer = false
    @State private var showTmdbMatch = false
    @State private var appliedTmdb: TmdbResult?
    @State private var posterPool: [String] = []
    @State private var posterIndex = 0
    @AppStorage(PosterPoolStore.modeKey) private var posterModeRaw = PosterDisplayMode.fixed.rawValue

    private var v: CmsVideo { detail ?? video }

    private var posterMode: PosterDisplayMode { PosterDisplayMode.from(posterModeRaw) }

    /// 详情页当前海报地址：池子（TMDB 海报池）里按模式取图；没有池子时用原始封面。
    private var currentPosterURL: String {
        guard posterPool.indices.contains(posterIndex) else { return v.pic }
        if let url = TmdbTools.posterURL(path: posterPool[posterIndex], config: TmdbStore.load()) {
            return url.absoluteString
        }
        return v.pic
    }

    private var episodes: [CmsEpisode] {
        guard v.episodes.indices.contains(sourceIndex) else { return [] }
        return v.episodes[sourceIndex]
    }

    private var orderedEpisodes: [CmsEpisode] {
        EpisodeNameTools.ordered(episodes, order: episodeOrder)
    }

    private var selectedVideo: CmsVideo {
        let eps = v.episodes
        return CmsVideo(
            id: v.id, name: v.name, pic: v.pic, remark: v.remark, year: v.year,
            typeName: v.typeName, area: v.area, lang: v.lang, actor: v.actor,
            director: v.director, content: v.content, playFrom: v.playFrom,
            episodes: [eps.indices.contains(sourceIndex) ? eps[sourceIndex] : []],
            siteKey: v.siteKey
        )
    }

    private var metaText: String {
        [v.year, v.area, v.typeName].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var currentLineName: String {
        guard v.playFrom.indices.contains(sourceIndex) else { return "" }
        return v.playFrom[sourceIndex]
    }

    var body: some View {
        ScrollViewContent(
            video: v, posterURL: currentPosterURL, metaText: metaText, loading: loading, errorText: errorText,
            introExpanded: $introExpanded, playFrom: v.playFrom, sourceIndex: $sourceIndex,
            currentLineName: currentLineName, episodes: episodes, orderedEpisodes: orderedEpisodes,
            episodeOrder: $episodeOrder, simplifiedNames: $simplifiedNames, jumpTarget: $jumpTarget,
            jumpError: jumpError, listMode: modPrefs.episodeListMode == "list",
            allVideos: appState.videos, siteKey: site.key, activeSiteKey: appState.activeSiteKey,
            site: site, onJump: { jumpToEpisode() }, onPlay: { ep in play(ep) }
        )
        .navigationTitle(v.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(content: detailToolbar)
        .task {
            loadSavedPosterPool()
            await loadDetailIfNeeded()
        }
        .task(id: "\(posterModeRaw)-\(posterPool.count)-\(appliedTmdb?.id ?? 0)") {
            // 海报轮播：只有轮播模式且池子里多于一张时才跑；单一计时链，换剧/换模式/换池时旧链被自动取消。
            guard posterMode == .carousel, posterPool.count > 1 else { return }
            var carouselGuard = PosterCarouselGuard()
            let token = carouselGuard.restart()
            while !Task.isCancelled {
                let interval = UInt64(PosterCarouselGuard.interval * 1_000_000_000)
                try? await Task.sleep(nanoseconds: interval)
                if Task.isCancelled { break }
                let now = Date().timeIntervalSince1970
                guard carouselGuard.consumeFlip(token: token, now: now) else { continue }
                posterIndex = PosterPoolPicker.nextIndex(mode: .carousel, currentIndex: posterIndex, poolCount: posterPool.count)
            }
        }
        .contextMenu {
            Button {
                if let firstEp = episodes.first {
                    downloads.enqueue(video: v, episode: firstEp)
                }
            } label: {
                Label("下载当前剧集", systemImage: "arrow.down.circle")
            }
            Button {
                appState.toggleFavorite(v)
            } label: {
                Label(appState.isFavorite(v) ? "取消收藏" : "收藏", systemImage: appState.isFavorite(v) ? "star.slash" : "star")
            }
            NavigationLink {
                OtherSourcesView(video: v)
            } label: {
                Label("查找其它站源", systemImage: "magnifyingglass")
            }
            Button {
                showTmdbMatch = true
            } label: {
                Label("匹配 TMDB 封面", systemImage: "photo.on.rectangle")
            }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            if let pv = playerVideo, let ep = activeEpisode {
                NavigationStack {
                    PlayerView(video: pv, episode: ep)
                }
            }
        }
        .sheet(isPresented: $showTmdbMatch) {
            TmdbMatchView(video: v) { result in
                applyTmdb(result)
            }
        }
        .onChange(of: sourceIndex) { newValue in
            rememberLine(index: newValue)
        }
        .onChange(of: posterModeRaw) { newValue in
            let count = posterPool.count
            posterIndex = PosterPoolPicker.initialIndex(mode: PosterDisplayMode.from(newValue), poolCount: count, random: { count > 0 ? Int.random(in: 0..<count) : 0 })
        }
    }

    /// 应用 TMDB 匹配：替换封面与简介（用匹配结果构造新影片）。
    private func applyTmdb(_ result: TmdbResult) {
        guard let url = TmdbTools.posterURL(path: result.posterPath, config: TmdbStore.load()) else { return }
        let newV = CmsVideo(
            id: v.id, name: v.name, pic: url.absoluteString, remark: v.remark, year: result.year.isEmpty ? v.year : result.year,
            typeName: v.typeName, area: v.area, lang: v.lang, actor: v.actor, director: v.director,
            content: result.overview.isEmpty ? v.content : result.overview, playFrom: v.playFrom,
            episodes: v.episodes, siteKey: v.siteKey
        )
        detail = newV
        appliedTmdb = result
        loadPosterPool(tmdbId: result.id)
    }

    /// 拉取 TMDB 海报池并按当前展示模式刷新索引，同时缓存到本地供下次进入恢复。
    private func loadPosterPool(tmdbId: Int) {
        Task { @MainActor in
            guard let pool = try? await TmdbClient().posterPool(id: tmdbId), !pool.isEmpty else { return }
            posterPool = pool
            let count = pool.count
            posterIndex = PosterPoolPicker.initialIndex(mode: posterMode, poolCount: count, random: { Int.random(in: 0..<count) })
            PosterPoolStore.save(SavedPosterPool(tmdbId: tmdbId, paths: pool), siteKey: site.key, videoId: v.id)
        }
    }

    /// 进入详情时恢复上次缓存的 TMDB 海报池（固定/随机/轮播各自按规则取初始图）。
    private func loadSavedPosterPool() {
        guard let saved = PosterPoolStore.load(siteKey: site.key, videoId: video.id) else { return }
        posterPool = saved.paths
        let count = saved.paths.count
        posterIndex = PosterPoolPicker.initialIndex(mode: posterMode, poolCount: count, random: { Int.random(in: 0..<count) })
    }

    @ToolbarContentBuilder
    private func detailToolbar() -> some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                appState.toggleFavorite(v)
            } label: {
                Image(systemName: appState.isFavorite(v) ? "star.fill" : "star")
                    .foregroundStyle(appState.isFavorite(v) ? Color.yellow : Color.primary)
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                appState.toggleTrack(v)
            } label: {
                Image(systemName: appState.isTracked(v) ? "bell.fill" : "bell")
                    .foregroundStyle(appState.isTracked(v) ? Color.orange : Color.primary)
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                if let firstEp = episodes.first {
                    downloads.enqueue(video: v, episode: firstEp)
                }
            } label: {
                Image(systemName: "arrow.down.circle")
            }
        }
    }

    private func play(_ ep: CmsEpisode) {
        LineFollowStore.remember(siteKey: site.key, videoId: v.id, lineName: currentLineName)
        let sv = selectedVideo
        appState.recordWatch(video: sv, episode: ep)
        playerVideo = sv
        activeEpisode = ep
        showPlayer = true
    }

    private func rememberLine(index: Int) {
        guard v.playFrom.indices.contains(index) else { return }
        LineFollowStore.remember(siteKey: site.key, videoId: v.id, lineName: v.playFrom[index])
    }

    private func jumpToEpisode() {
        guard let n = Int(jumpTarget.trimmingCharacters(in: .whitespaces)), let clamped = EpisodeRange.clamp(n, in: episodes) else {
            jumpError = "请输入有效集数"
            return
        }
        guard let idx = EpisodeNameTools.index(ofEpisode: clamped, in: episodes) else {
            jumpError = "未找到第 \(clamped) 集"
            return
        }
        jumpError = nil
        play(episodes[idx])
    }

    private func applyFollowedLine() {
        guard v.playFrom.count > 1 else { return }
        if let saved = LineFollowStore.lineName(siteKey: site.key, videoId: v.id),
           let idx = v.playFrom.firstIndex(of: saved), idx != sourceIndex {
            sourceIndex = idx
        }
    }

    @MainActor
    private func loadDetailIfNeeded() async {
        applyFollowedLine()
        let hasEpisodes = !video.episodes.isEmpty && video.episodes.contains { !$0.isEmpty }
        if hasEpisodes && !video.playFrom.isEmpty {
            maybeAutoPlay()
            return
        }
        let usePython = PythonSpiderClient.requiresPython(site)
        guard site.isCms || usePython || (site.isSpider && appState.jsSpiderReady) else {
            if site.isSpider {
                errorText = site.isJarSpider
                    ? "该站点是 Android JAR 爬虫源；可到「我的 → Python 源导入」导入同名 Python 源（\(PythonSourceTools.localFileName(forAPI: site.api) ?? "csp_xxx.py")）后重试，或换用 HTTP / JS / Python 源"
                    : "该片源是爬虫源，需先在「我的 → JS 爬虫运行时」启动 JS 运行时"
            }
            return
        }
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let d: CmsVideo
            if usePython {
                d = try await PythonSpiderClient(site: site).detail(id: video.id)
            } else if site.isSpider {
                d = try await JSSpiderClient().detail(site: site, id: video.id)
            } else {
                d = try await CmsClient.detail(site: site, id: video.id)
            }
            if !d.episodes.isEmpty && d.episodes.contains(where: { !$0.isEmpty }) {
                detail = d
                sourceIndex = 0
                errorText = nil
                applyFollowedLine()
                maybeAutoPlay()
            } else {
                errorText = "该影片没有可播放的剧集列表"
            }
        } catch {
            errorText = "详情加载失败：\(CmsClient.friendly(error))"
        }
    }

    private func maybeAutoPlay() {
        guard modPrefs.detailAutoPlay, !autoPlayed, let first = orderedEpisodes.first else { return }
        autoPlayed = true
        play(first)
    }
}

// MARK: - 子视图（拆小，避免 SwiftUI 类型检查超时）

private struct ScrollViewContent: View {
    let video: CmsVideo
    let posterURL: String
    let metaText: String
    let loading: Bool
    let errorText: String?
    @Binding var introExpanded: Bool
    let playFrom: [String]
    @Binding var sourceIndex: Int
    let currentLineName: String
    let episodes: [CmsEpisode]
    let orderedEpisodes: [CmsEpisode]
    @Binding var episodeOrder: EpisodeOrder
    @Binding var simplifiedNames: Bool
    @Binding var jumpTarget: String
    let jumpError: String?
    let listMode: Bool
    let allVideos: [CmsVideo]
    let siteKey: String
    let activeSiteKey: String?
    let site: TVBoxSite
    let onJump: () -> Void
    let onPlay: (CmsEpisode) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DetailHeaderView(video: video, posterURL: posterURL, metaText: metaText)
            if loading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在获取播放地址…").font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let e = errorText {
                Text(e).font(.caption).foregroundStyle(.orange)
            }
            DetailIntroView(content: video.content, expanded: $introExpanded)
            DetailSourcePickerView(playFrom: playFrom, sourceIndex: $sourceIndex, currentLineName: currentLineName)
            DetailEpisodeSectionView(
                episodes: episodes,
                orderedEpisodes: orderedEpisodes,
                order: $episodeOrder,
                simplified: $simplifiedNames,
                jumpTarget: $jumpTarget,
                jumpError: jumpError,
                listMode: listMode,
                onJump: onJump,
                onPlay: onPlay
            )
            DetailRecommendationsView(videos: allVideos, currentId: video.id, siteKey: siteKey, activeSiteKey: activeSiteKey, site: site)
            }
            .padding()
        }
    }
}

private struct DetailHeaderView: View {
    let video: CmsVideo
    let posterURL: String
    let metaText: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PosterImage(url: posterURL, width: 110, height: 150)
            VStack(alignment: .leading, spacing: 5) {
                Text(video.name).font(.title3.bold())
                if !video.remark.isEmpty {
                    Text(video.remark).font(.caption).foregroundStyle(.secondary)
                }
                if !metaText.isEmpty {
                    Text(metaText).font(.caption).foregroundStyle(.secondary)
                }
                if !video.director.isEmpty {
                    Text("导演：\(video.director)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if !video.actor.isEmpty {
                    Text("主演：\(video.actor)").font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct DetailIntroView: View {
    let content: String
    @Binding var expanded: Bool

    var body: some View {
        if !content.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("简介").font(.headline)
                Text(content)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(expanded ? nil : 3)
                if content.count > 60 {
                    Button(expanded ? "收起简介" : "展开简介") {
                        withAnimation { expanded.toggle() }
                    }
                    .font(.caption)
                }
            }
        }
    }
}

private struct DetailSourcePickerView: View {
    let playFrom: [String]
    @Binding var sourceIndex: Int
    let currentLineName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if playFrom.count > 1 {
                // 线路探测：按质量（4K/蓝光/HD/HLS）降序展示，tag 仍是原索引
                let pairs = playFrom.enumerated().map { (name: $0.element, index: $0.offset) }
                    .sorted { LineProbe.quality($0.name) > LineProbe.quality($1.name) }
                Picker("播放源", selection: $sourceIndex) {
                    ForEach(pairs, id: \.index) { item in
                        Text(lineLabel(item.name)).tag(item.index)
                    }
                }
                .pickerStyle(.menu)
            }
            if !currentLineName.isEmpty {
                HStack(spacing: 6) {
                    Text("线路：\(currentLineName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if BadgePackStore.badgeLabel(for: currentLineName).isEmpty {
                        if let badge = LineBadge.badge(for: currentLineName) {
                            Text("（\(badge)）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        LineBadgePackView(lineName: currentLineName)
                    }
                }
            }
        }
    }

    private func lineLabel(_ name: String) -> String {
        var label = name
        // 线路徽章包优先（Gold 默认），没有命中再退回内置文字推断。
        let packLabel = BadgePackStore.badgeLabel(for: name)
        let fallbackLabel = LineBadge.badge(for: name)
        if !packLabel.isEmpty {
            label += " · \(packLabel)"
        } else if let badge = fallbackLabel {
            label += " · \(badge)"
        }
        if let probe = Optional(LineProbe.label(name)), !probe.isEmpty, probe != fallbackLabel, !packLabel.contains(probe) {
            label += " · \(probe)"
        }
        return label
    }
}

private struct DetailEpisodeSectionView: View {
    let episodes: [CmsEpisode]
    let orderedEpisodes: [CmsEpisode]
    @Binding var order: EpisodeOrder
    @Binding var simplified: Bool
    @Binding var jumpTarget: String
    let jumpError: String?
    let listMode: Bool
    let onJump: () -> Void
    let onPlay: (CmsEpisode) -> Void

    var body: some View {
        if episodes.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                headerRow
                jumpRow
                if listMode {
                    episodeList
                } else {
                    episodeGrid
                }
            }
        }
    }

    private var headerRow: some View {
        HStack {
            Text("选集（\(episodes.count)）").font(.headline)
            Spacer()
            Button(order == .ascending ? "倒序" : "正序") {
                order = order == .ascending ? .descending : .ascending
            }
            .font(.caption)
            Button(simplified ? "完整集名" : "精简集名") {
                simplified.toggle()
            }
            .font(.caption)
        }
    }

    private var jumpRow: some View {
        HStack(spacing: 6) {
            TextField("跳转到第 N 集", text: $jumpTarget)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 140)
            Button("跳转", action: onJump)
                .font(.caption)
            if let e = jumpError {
                Text(e).font(.caption2).foregroundStyle(.orange)
            }
        }
    }

    private var episodeGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 8)], spacing: 8) {
            ForEach(Array(orderedEpisodes.enumerated()), id: \.offset) { item in
                Button {
                    onPlay(item.element)
                } label: {
                    Text(episodeTitle(item.element))
                        .font(.footnote)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .padding(.horizontal, 4)
                        .background(Color(uiColor: .secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var episodeList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(orderedEpisodes.enumerated()), id: \.offset) { item in
                Button {
                    onPlay(item.element)
                } label: {
                    HStack {
                        Text(episodeTitle(item.element))
                            .font(.subheadline)
                        Spacer()
                        Image(systemName: "play.circle")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func episodeTitle(_ ep: CmsEpisode) -> String {
        simplified ? EpisodeNameTools.simplified(ep.name) : ep.name
    }
}

private struct DetailRecommendationsView: View {
    let videos: [CmsVideo]
    let currentId: String
    let siteKey: String
    let activeSiteKey: String?
    let site: TVBoxSite

    var body: some View {
        let recs = Array(videos.filter { $0.id != currentId && $0.siteKey == siteKey }.prefix(12))
        if !recs.isEmpty && activeSiteKey == siteKey {
            VStack(alignment: .leading, spacing: 8) {
                Text("猜你喜欢").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(recs) { item in
                            NavigationLink {
                                DetailView(video: item, site: site)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    PosterImage(url: item.pic, width: 100, height: 140)
                                    Text(item.name)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .frame(width: 100, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
