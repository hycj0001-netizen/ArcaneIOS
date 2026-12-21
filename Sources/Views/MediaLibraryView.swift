import SwiftUI

/// 媒体库（对应 `MediaLibrary` / `MediaLibraryPosterFill`）：收藏 + 历史里的影片去重聚合展示。
struct MediaLibraryView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("arcane.posterStyle") private var styleRaw = PosterStyle.rounded.rawValue
    @State private var group: MediaLibraryGroup = .site
    @State private var showCaption: Bool = true

    private var style: PosterStyle { PosterStyle.from(styleRaw) }
    private var allVideos: [CmsVideo] { MediaLibraryTools.merge(favorites: appState.favorites, history: appState.history) }
    private var groups: [(name: String, videos: [CmsVideo])] { MediaLibraryTools.group(allVideos, by: group) }

    var body: some View {
        VStack(spacing: 0) {
            Picker("分组", selection: $group) {
                ForEach(MediaLibraryGroup.allCases) { g in
                    Text(g.displayName).tag(g)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 6)

            if allVideos.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "square.stack.3d.up").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("媒体库还没有内容").font(.headline)
                    Text("收藏影片或观看后，这里会自动聚合展示。").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                        Section(g.name) {
                            posterRows(g.videos)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("媒体库")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Picker("海报样式", selection: $styleRaw) {
                        ForEach(PosterStyle.allCases) { s in
                            Text(s.displayName).tag(s.rawValue)
                        }
                    }
                    Toggle("显示标题", isOn: $showCaption)
                    Text("共 \(allVideos.count) 部影片").font(.caption)
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
            }
        }
    }

    private func posterRows(_ videos: [CmsVideo]) -> some View {
        let columns = [GridItem(.adaptive(minimum: style == .petal ? 90 : 100), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 14) {
            ForEach(videos) { video in
                posterCell(video)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func posterCell(_ video: CmsVideo) -> some View {
        if let site = appState.site(for: video.siteKey) {
            NavigationLink {
                DetailView(video: video, site: site)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    PosterImage(url: video.pic, height: style == .petal ? 140 : 150)
                        .clipShape(RoundedRectangle(cornerRadius: style.cornerRadius))
                        .overlay(alignment: .topLeading) {
                            VideoBadgesOverlay(video: video).padding(4)
                        }
                    if showCaption {
                        Text(MediaLibraryTools.caption(video.name))
                            .font(.footnote)
                            .lineLimit(1)
                            .foregroundStyle(.primary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }
}
