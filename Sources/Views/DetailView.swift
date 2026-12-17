import SwiftUI

struct DetailView: View {
    let video: CmsVideo
    let site: TVBoxSite

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var modPrefs: ModPrefs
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

    private var v: CmsVideo { detail ?? video }

    private var episodes: [CmsEpisode] {
        guard v.episodes.indices.contains(sourceIndex) else { return [] }
        return v.episodes[sourceIndex]
    }

    private var orderedEpisodes: [CmsEpisode] {
        EpisodeNameTools.ordered(episodes, order: episodeOrder)
    }

    /// 当前选中的播放源下的影片（episodes 已按 sourceIndex 选好线路）。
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                loadingRow
                errorRow
                introSection
                sourceSection
                episodeSection
                recommendationsSection
            }
            .padding()
        }
        .navigationTitle(v.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    appState.toggleFavorite(v)
                } label: {
                    Image(systemName: appState.isFavorite(v) ? "star.fill" : "star")
                        .foregroundStyle(appState.isFavorite(v) ? Color.yellow : Color.primary)
                }
            }
        }
        .task {
            await loadDetailIfNeeded()
        }
        .navigationDestination(item: $activeEpisode) { ep in
            PlayerView(video: selectedVideo, episode: ep)
        }
        .onChange(of: sourceIndex) { _, newValue in
            rememberLine(index: newValue)
        }
    }

    @ViewBuilder
    private var loadingRow: some View {
        if loading {
            HStack(spacing: 8) {
                ProgressView()
                Text("正在获取播放地址…").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var errorRow: some View {
        if let e = errorText {
            Text(e).font(.caption).foregroundStyle(.orange)
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            PosterImage(url: v.pic, width: 110, height: 150)
            VStack(alignment: .leading, spacing: 5) {
                Text(v.name).font(.title3.bold())
                if !v.remark.isEmpty {
                    Text(v.remark).font(.caption).foregroundStyle(.secondary)
                }
                if !metaText.isEmpty {
                    Text(metaText).font(.caption).foregroundStyle(.secondary)
                }
                if !v.director.isEmpty {
                    Text("导演：\(v.director)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if !v.actor.isEmpty {
                    Text("主演：\(v.actor)").font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - 简介（展开/收起）

    private var introSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !v.content.isEmpty {
                Text("简介").font(.headline)
                Text(v.content)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(introExpanded ? nil : 3)
                if v.content.count > 60 {
                    Button(introExpanded ? "收起简介" : "展开简介") {
                        withAnimation { introExpanded.toggle() }
                    }
                    .font(.caption)
                }
            }
        }
    }

    // MARK: - 播放源（线路）

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if v.playFrom.count > 1 {
                Picker("播放源", selection: $sourceIndex) {
                    ForEach(Array(v.playFrom.enumerated()), id: \.offset) { item in
                        Text(item.element + (LineBadge.badge(for: item.element).map { " · \($0)" } ?? "")).tag(item.offset)
                    }
                }
                .pickerStyle(.menu)
            }
            if let badge = LineBadge.badge(for: currentLineName) {
                Text("线路：\(currentLineName)（\(badge)）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !currentLineName.isEmpty {
                Text("线路：\(currentLineName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 选集

    @ViewBuilder
    private var episodeSection: some View {
        if episodes.isEmpty {
            if (detail != nil || video.episodes.isEmpty) && errorText == nil && !loading {
                Text("该影片没有可播放的剧集列表")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            episodeSectionContent
        }
    }

    private var episodeSectionContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            episodeHeaderRow
            episodeJumpRow
            if modPrefs.episodeListMode == "list" {
                episodeList
            } else {
                episodeGrid
            }
        }
    }

    private var episodeHeaderRow: some View {
        HStack {
            Text("选集（\(episodes.count)）").font(.headline)
            Spacer()
            Button(episodeOrder == .ascending ? "倒序" : "正序") {
                episodeOrder = episodeOrder == .ascending ? .descending : .ascending
            }
            .font(.caption)
            Button(simplifiedNames ? "完整集名" : "精简集名") {
                simplifiedNames.toggle()
            }
            .font(.caption)
        }
    }

    private var episodeJumpRow: some View {
        HStack(spacing: 6) {
            TextField("跳转到第 N 集", text: $jumpTarget)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 140)
            Button("跳转") { jumpToEpisode() }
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
                    play(item.element)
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
                    play(item.element)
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
        simplifiedNames ? EpisodeNameTools.simplified(ep.name) : ep.name
    }

    // MARK: - 猜你喜欢

    @ViewBuilder private var recommendationsSection: some View {
        let recs = appState.videos.filter { $0.id != v.id && $0.siteKey == site.key }.prefix(12)
        if !recs.isEmpty && appState.activeSiteKey == site.key {
            VStack(alignment: .leading, spacing: 8) {
                Text("猜你喜欢").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(recs)) { item in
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

    // MARK: - 行为

    private func play(_ ep: CmsEpisode) {
        LineFollowStore.remember(siteKey: site.key, videoId: v.id, lineName: currentLineName)
        appState.recordWatch(video: selectedVideo, episode: ep)
        activeEpisode = ep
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

    /// 换线跟随：进入详情后若记住过线路名，自动切到该线路。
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
        guard site.isCms else { return }
        if loading { return }
        loading = true
        defer { loading = false }
        do {
            let d = try await CmsClient.detail(site: site, id: video.id)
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

    /// `DetailAuto`：进入详情页自动播放第一集（受 mod 偏好 `detail_autoplay` 控制）。
    private func maybeAutoPlay() {
        guard modPrefs.detailAutoPlay, !autoPlayed, let first = orderedEpisodes.first else { return }
        autoPlayed = true
        play(first)
    }
}
