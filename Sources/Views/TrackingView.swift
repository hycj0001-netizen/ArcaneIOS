import SwiftUI

/// 追剧列表（对应「最近追剧」与 `WatchLibraryScreensKt` 的追剧管理）。
struct TrackingView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            if appState.trackedShows.isEmpty {
                Text("还没有追剧，在详情页点「追剧」即可加入").foregroundStyle(.secondary)
            }
            ForEach(appState.trackedShows) { entry in
                if let site = appState.site(for: entry.video.siteKey) {
                    NavigationLink {
                        DetailView(video: entry.video, site: site)
                    } label: {
                        HStack(spacing: 10) {
                            PosterImage(url: entry.video.pic, width: 54, height: 76)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(entry.video.name).font(.subheadline).lineLimit(2)
                                    if entry.hasUpdate {
                                        Text("更新")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.red)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(TrackingTools.updateSummary(entry))
                                    .font(.caption)
                                    .foregroundStyle(entry.hasUpdate ? Color.orange : .secondary)
                                    .lineLimit(1)
                                Text("上次检查：\(Self.relative(entry.lastCheckedAt))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    // 当前订阅已没有该站源：仍展示条目，可左滑删除
                    HStack(spacing: 10) {
                        PosterImage(url: entry.video.pic, width: 54, height: 76)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.video.name).font(.subheadline).lineLimit(2)
                            Text("站源不在当前订阅中").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete(perform: appState.removeTracked)
            if let err = appState.trackingError {
                Text(err).font(.caption).foregroundStyle(.orange)
            }
        }
        .navigationTitle("我的追剧")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    TrackingCalendarView()
                } label: {
                    Image(systemName: "calendar")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    ScheduleView()
                } label: {
                    Image(systemName: "calendar.badge.clock")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await appState.refreshTracking() }
                } label: {
                    if appState.trackingRefreshing { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                }
                .disabled(appState.trackingRefreshing || appState.trackedShows.isEmpty)
            }
        }
    }

    static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }
}
