import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var appState: AppState
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Group {
                if appState.config == nil {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("先添加订阅，再来搜索")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    resultList
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "搜索影片、剧集")
            .onSubmit(of: .search) {
                Task { await appState.search(query) }
            }
        }
    }

    @ViewBuilder private var resultList: some View {
        switch appState.searchState {
        case .idle:
            Text("输入关键字后回车，将聚合搜索所有 HTTP 采集站点")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loading:
            ProgressView("正在搜索「\(appState.searchKeyword)」…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            Text(message)
                .font(.footnote)
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            if appState.searchResults.isEmpty {
                Text("没有找到「\(appState.searchKeyword)」相关内容")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(appState.searchResults) { video in
                    if let site = appState.site(for: video.siteKey) {
                        NavigationLink {
                            DetailView(video: video, site: site)
                        } label: {
                            HStack(spacing: 10) {
                                PosterImage(url: video.pic, width: 54, height: 76)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(video.name)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                    Text(subtitle(for: video, site: site))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func subtitle(for video: CmsVideo, site: TVBoxSite) -> String {
        var parts = [site.name]
        if !video.remark.isEmpty { parts.append(video.remark) }
        if video.year.isEmpty == false { parts.append(video.year) }
        return parts.joined(separator: " · ")
    }
}
