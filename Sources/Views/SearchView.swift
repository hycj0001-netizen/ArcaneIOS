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
                    resultArea
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "影片、剧集；!精确  @源名 指定站源")
            .onSubmit(of: .search) {
                Task { await appState.search(query) }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        appState.setSearchGridMode(!appState.searchGridMode)
                    } label: {
                        Image(systemName: appState.searchGridMode ? "list.bullet" : "square.grid.2x2")
                    }
                }
            }
        }
    }

    @ViewBuilder private var resultArea: some View {
        switch appState.searchState {
        case .idle:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hotSearchSection
                    if !appState.searchHistory.isEmpty {
                        historySection
                    }
                    siteSection
                    Text("提示：输入「!关键词」只保留片名完全包含关键词的结果；输入「@源名 关键词」只搜索指定站源。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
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
                VStack(spacing: 8) {
                    Text("没有找到「\(appState.searchKeyword)」相关内容")
                        .foregroundStyle(.secondary)
                    Text("换个关键词，或去掉「!」精确搜索再试")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                resultContent
            }
        }
    }

    private var hotSearchSection: some View {
        let hot = HotSearchTools.topKeywords(from: appState.searchHistory)
        return Group {
            if !hot.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("热搜榜").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(Array(hot.enumerated()), id: \.offset) { _, item in
                            Button {
                                query = item.keyword
                                Task { await appState.search(item.keyword) }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(item.keyword).font(.footnote).lineLimit(1)
                                    if !HotSearchTools.badge(item.count).isEmpty {
                                        Text(HotSearchTools.badge(item.count))
                                            .font(.caption2.bold())
                                            .foregroundStyle(.red)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color(uiColor: .secondarySystemBackground))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("搜索历史").font(.headline)
                Spacer()
                Button("清空") { appState.clearSearchHistory() }
                    .font(.caption)
            }
            let columns = [GridItem(.adaptive(minimum: 80), spacing: 8)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(appState.searchHistory) { entry in
                    HStack(spacing: 4) {
                        Button {
                            query = entry.keyword
                            Task { await appState.search(entry.keyword) }
                        } label: {
                            Text(entry.keyword)
                                .font(.footnote)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color(uiColor: .secondarySystemBackground))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        Button {
                            appState.removeSearchHistory(entry.keyword)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var siteSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("搜索站源").font(.headline)
                Spacer()
                Text("已选 \(appState.orderedSearchSites.count)").font(.caption).foregroundStyle(.secondary)
            }
            if appState.orderedSearchSites.isEmpty {
                Text("当前订阅没有可用的 HTTP 采集站点")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(appState.orderedSearchSites) { site in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(site.name).font(.subheadline)
                            Text(site.api).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button {
                            appState.togglePinnedSearchSite(site)
                        } label: {
                            Image(systemName: appState.isSearchSitePinned(site) ? "pin.fill" : "pin")
                                .foregroundStyle(appState.isSearchSitePinned(site) ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    @ViewBuilder private var resultContent: some View {
        if appState.searchGridMode {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 14) {
                    ForEach(appState.searchResults) { video in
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
                .padding(.top, 8)
            }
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

    private func subtitle(for video: CmsVideo, site: TVBoxSite) -> String {
        var parts = [site.name]
        if !video.remark.isEmpty { parts.append(video.remark) }
        if !video.year.isEmpty { parts.append(video.year) }
        return parts.joined(separator: " · ")
    }
}
