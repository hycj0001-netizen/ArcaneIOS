import SwiftUI

/// 观看历史入口：复用 PlayerView 直接续播。
struct HistoryView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showClearConfirm = false

    var body: some View {
        List {
            if appState.history.isEmpty {
                Text("还没有观看记录").foregroundStyle(.secondary)
            }
            ForEach(appState.history) { item in
                NavigationLink {
                    PlayerView(video: item.video, episode: item.episode)
                } label: {
                    HStack(spacing: 10) {
                        PosterImage(url: item.video.pic, width: 54, height: 76)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Text(item.video.name).font(.subheadline).lineLimit(2)
                                if HistoryTools.isFavorited(item, favorites: appState.favorites) {
                                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                                }
                            }
                            Text(item.episode.name).font(.caption).foregroundStyle(.secondary)
                            if let site = appState.site(for: item.video.siteKey) {
                                Text(site.name).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .onDelete(perform: appState.removeHistory)
        }
        .navigationTitle("观看历史")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("清空未收藏历史") { appState.clearUnfavoritedHistory() }
                        .disabled(appState.history.isEmpty)
                    Button("清空全部历史", role: .destructive) { showClearConfirm = true }
                        .disabled(appState.history.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("确定清空全部观看历史？", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清空全部", role: .destructive) { appState.clearHistory() }
            Button("取消", role: .cancel) {}
        }
    }
}
