import SwiftUI

struct FavoritesView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            if appState.favorites.isEmpty {
                Text("还没有收藏").foregroundStyle(.secondary)
            }
            ForEach(appState.favorites) { video in
                if let site = appState.site(for: video.siteKey) {
                    NavigationLink {
                        DetailView(video: video, site: site)
                    } label: {
                        HStack(spacing: 10) {
                            PosterImage(url: video.pic, width: 54, height: 76)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(video.name).font(.subheadline).lineLimit(2)
                                Text(subtitle(for: video, site: site))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .onDelete(perform: appState.removeFavorites)
        }
        .navigationTitle("我的收藏")
    }

    private func subtitle(for video: CmsVideo, site: TVBoxSite) -> String {
        var parts = [site.name]
        if !video.remark.isEmpty { parts.append(video.remark) }
        return parts.joined(separator: " · ")
    }
}
