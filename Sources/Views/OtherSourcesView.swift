import SwiftUI

/// 同片其它站源（对应 `DetailAndPersonKt` 的「查找可播放站源」）。
struct OtherSourcesView: View {
    let video: CmsVideo
    @EnvironmentObject private var appState: AppState
    @State private var results: [CmsVideo] = []
    @State private var loading = false
    @State private var searched = false

    private var others: [CmsVideo] { OtherSourcesTools.sameTitleDifferentSite(results: results, current: video) }
    private var groups: [(siteKey: String, videos: [CmsVideo])] { OtherSourcesTools.groupBySite(others) }

    var body: some View {
        List {
            if !searched {
                Section {
                    Button("在所有站源搜索「\(video.name)」") { Task { await search() } }
                }
            } else if loading {
                HStack { ProgressView(); Text("正在搜索其它站源…") }
            } else if others.isEmpty {
                Text("没有找到其它站源的同片资源").foregroundStyle(.secondary)
            } else {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    Section(g.siteKey) {
                        ForEach(g.videos) { item in
                            if let site = appState.site(for: item.siteKey) {
                                NavigationLink {
                                    DetailView(video: item, site: site)
                                } label: {
                                    HStack(spacing: 8) {
                                        PosterImage(url: item.pic, width: 40, height: 56)
                                        VStack(alignment: .leading) {
                                            Text(item.name).font(.subheadline).lineLimit(1)
                                            Text(item.remark).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("其它站源")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("重新搜索") { Task { await search() } }
            }
        }
    }

    private func search() async {
        loading = true
        searched = true
        await appState.search(video.name)
        results = appState.searchResults
        loading = false
    }
}
