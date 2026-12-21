import SwiftUI

/// 追剧日历（对应 `WatchLibraryScreensKt` 的「播出日历 / 最近优先 / 最早优先 / 只看今天」的更新追踪视图）。
struct TrackingCalendarView: View {
    @EnvironmentObject private var appState: AppState
    @State private var newestFirst = true
    /// 筛选模式：0 全部 / 1 只看更新 / 2 只看今天。
    @State private var filterMode = 0

    private var entries: [TrackedShow] {
        let list = TrackingCalendarTools.filter(appState.trackedShows, mode: filterMode)
        return list.sorted { newestFirst ? $0.lastCheckedAt > $1.lastCheckedAt : $0.lastCheckedAt < $1.lastCheckedAt }
    }

    private var groups: [(day: Date, entries: [TrackedShow])] {
        TrackingCalendarTools.groupByDay(entries, newestFirst: newestFirst)
    }

    var body: some View {
        List {
            if appState.trackedShows.isEmpty {
                Text("还没有追剧，在详情页点「追剧」加入后这里按日期展示更新").foregroundStyle(.secondary)
            } else if entries.isEmpty {
                Text("没有发现更新的追剧").foregroundStyle(.secondary)
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                Section(TrackingCalendarTools.dayTitle(group.day)) {
                    ForEach(group.entries) { entry in
                        if let site = appState.site(for: entry.video.siteKey) {
                            NavigationLink {
                                DetailView(video: entry.video, site: site)
                            } label: {
                                HStack(spacing: 10) {
                                    PosterImage(url: entry.video.pic, width: 46, height: 64)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(entry.video.name).font(.subheadline).lineLimit(1)
                                            if entry.hasUpdate {
                                                Text("更新").font(.caption2.bold()).foregroundStyle(.white)
                                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                                    .background(Color.red).clipShape(Capsule())
                                            }
                                        }
                                        Text(TrackingTools.updateSummary(entry)).font(.caption).foregroundStyle(entry.hasUpdate ? Color.orange : .secondary).lineLimit(1)
                                    }
                                }
                            }
                        } else {
                            Text(entry.video.name).font(.subheadline)
                        }
                    }
                }
            }
        }
        .navigationTitle("追剧日历")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        newestFirst.toggle()
                    } label: {
                        Text(newestFirst ? "排序：最近优先" : "排序：最早优先")
                    }
                    Button {
                        filterMode = 0
                    } label: {
                        Text("显示全部" + (filterMode == 0 ? " ✓" : ""))
                    }
                    Button {
                        filterMode = 1
                    } label: {
                        Text("只看有更新" + (filterMode == 1 ? " ✓" : ""))
                    }
                    Button {
                        filterMode = 2
                    } label: {
                        Text("只看今天" + (filterMode == 2 ? " ✓" : ""))
                    }
                    Button {
                        Task { await appState.refreshTracking() }
                    } label: {
                        Text("检查更新")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }
}
