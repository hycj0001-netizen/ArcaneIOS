import SwiftUI

struct DetailView: View {
    let video: CmsVideo
    let site: TVBoxSite

    @EnvironmentObject private var appState: AppState
    @State private var detail: CmsVideo?
    @State private var loading = false
    @State private var errorText: String?
    @State private var sourceIndex = 0

    private var v: CmsVideo { detail ?? video }

    private var episodes: [CmsEpisode] {
        guard v.episodes.indices.contains(sourceIndex) else { return [] }
        return v.episodes[sourceIndex]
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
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

                if loading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在获取播放地址…").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if let e = errorText {
                    Text(e).font(.caption).foregroundStyle(.orange)
                }

                if !v.content.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("简介").font(.headline)
                        Text(v.content).font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                if v.playFrom.count > 1 {
                    Picker("播放源", selection: $sourceIndex) {
                        ForEach(Array(v.playFrom.enumerated()), id: \.offset) { item in
                            Text(item.element).tag(item.offset)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if v.playFrom.count == 1, let only = v.playFrom.first {
                    Text("播放源：\(only)").font(.caption).foregroundStyle(.secondary)
                }

                if !episodes.isEmpty {
                    Text("选集（\(episodes.count)）").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 8)], spacing: 8) {
                        ForEach(Array(episodes.enumerated()), id: \.offset) { item in
                            NavigationLink {
                                PlayerView(video: selectedVideo, episode: item.element)
                            } label: {
                                Text(item.element.name)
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
                } else if !loading, detail != nil || video.episodes.isEmpty {
                    if errorText == nil && !loading {
                        Text("该影片没有可播放的剧集列表")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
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
    }

    @MainActor
    private func loadDetailIfNeeded() async {
        let hasEpisodes = !video.episodes.isEmpty && video.episodes.contains { !$0.isEmpty }
        if hasEpisodes && !video.playFrom.isEmpty { return }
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
            } else {
                errorText = "该影片没有可播放的剧集列表"
            }
        } catch {
            errorText = "详情加载失败：\(CmsClient.friendly(error))"
        }
    }
}
