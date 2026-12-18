import SwiftUI

/// 搜索站源（对应 `HomeScreenKt` 的「搜索站源」快捷入口）：选择某个站源并只搜该站源。
struct SiteSearchView: View {
    @EnvironmentObject private var appState: AppState
    @State private var keyword = ""
    @State private var siteKey: String?

    private var sites: [TVBoxSite] { appState.orderedSearchSites }

    private var selectedSite: TVBoxSite? {
        sites.first { $0.key == siteKey } ?? sites.first
    }

    var body: some View {
        VStack(spacing: 0) {
            siteChips
            resultArea
        }
        .navigationTitle("搜索站源")
        .searchable(text: $keyword, prompt: "输入片名，只搜所选站源")
        .onSubmit(of: .search) { runSearch() }
        .onAppear {
            if siteKey == nil { siteKey = sites.first?.key }
        }
    }

    private var siteChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sites) { site in
                    Button {
                        siteKey = site.key
                    } label: {
                        HStack(spacing: 4) {
                            if appState.isSearchSitePinned(site) {
                                Image(systemName: "pin.fill").font(.caption2)
                            }
                            Text(site.name).font(.footnote).lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(site.key == selectedSite?.key ? Color.accentColor.opacity(0.22) : Color(uiColor: .secondarySystemBackground))
                        .foregroundStyle(site.key == selectedSite?.key ? Color.accentColor : Color.primary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder private var resultArea: some View {
        if sites.isEmpty {
            Text("当前订阅没有可搜索站源")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch appState.searchState {
            case .idle:
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                    Text("选择上方站源，输入片名后回车只搜该站源").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loading:
                ProgressView("正在搜索…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                Text(message).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded:
                if appState.searchResults.isEmpty {
                    Text("该站源没有找到相关内容").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(appState.searchResults) { video in
                        if let site = appState.site(for: video.siteKey) {
                            NavigationLink {
                                DetailView(video: video, site: site)
                            } label: {
                                HStack(spacing: 10) {
                                    PosterImage(url: video.pic, width: 46, height: 64)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(video.name).font(.subheadline).lineLimit(2)
                                        Text([video.remark, video.year].filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
    }

    private func runSearch() {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, let site = selectedSite else { return }
        Task { await appState.search("@\(site.name) \(k)") }
    }
}
