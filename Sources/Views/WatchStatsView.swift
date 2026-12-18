import SwiftUI

/// 观看活动（对应 `ProfileScreenKt`：本月观看、最近 7 天、刷剧 TOP3、类型分布）。
struct WatchStatsView: View {
    @EnvironmentObject private var appState: AppState

    private var stats: WatchStats { WatchStats.compute(from: appState.history) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryCards
                weekChart
                durationSection
                if !stats.topShows.isEmpty { topShowsSection }
                if !stats.genreDistribution.isEmpty { genreSection }
            }
            .padding()
        }
        .navigationTitle("观看活动")
    }

    private var summaryCards: some View {
        let s = stats
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
            statCard(title: "总观看", value: "\(s.totalCount)", unit: "条")
            statCard(title: "今日", value: "\(s.todayCount)", unit: "条")
            statCard(title: "最近7天", value: "\(s.weekCount)", unit: "条")
            statCard(title: "本月观看", value: "\(s.monthCount)", unit: "条")
            statCard(title: "电影", value: "\(s.movieCount)", unit: "部")
            statCard(title: "剧集", value: "\(s.seriesCount)", unit: "部")
            statCard(title: "观看时长", value: WatchDurationTools.formatHours(appState.totalWatchSeconds), unit: "")
        }
    }

    /// 观看时长排行（对应 `ProfileScreenKt` 的观看时长统计）。
    @ViewBuilder private var durationSection: some View {
        let top = WatchDurationTools.topShows(appState.watchDurations, limit: 5)
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("观看时长 TOP\(top.count)").font(.headline)
                ForEach(Array(top.enumerated()), id: \.offset) { idx, rec in
                    HStack {
                        Text("\(idx + 1)").font(.headline).foregroundStyle(Color.accentColor).frame(width: 22)
                        Text(rec.name).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text(WatchDurationTools.formatHours(rec.seconds)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func statCard(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title2.bold())
                Text(unit).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var weekChart: some View {
        let days = WatchStats.last7Days(from: appState.history)
        let maxCount = max(1, days.map { $0.count }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("最近7天").font(.headline)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, item in
                    VStack(spacing: 4) {
                        Text("\(item.count)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor.opacity(item.count == 0 ? 0.15 : 0.8))
                            .frame(height: CGFloat(max(4, 70 * item.count / maxCount)))
                        Text(item.day)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var topShowsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("刷剧 TOP3").font(.headline)
            ForEach(Array(stats.topShows.enumerated()), id: \.offset) { idx, item in
                HStack {
                    Text("\(idx + 1)").font(.headline).foregroundStyle(Color.accentColor).frame(width: 22)
                    Text(item.name).font(.subheadline).lineLimit(1)
                    Spacer()
                    Text("\(item.count) 次").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var genreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("类型分布").font(.headline)
            ForEach(Array(stats.genreDistribution.prefix(8).enumerated()), id: \.offset) { _, item in
                HStack {
                    Text(item.name).font(.caption).frame(width: 80, alignment: .leading)
                    GeometryReader { geo in
                        let ratio = stats.totalCount > 0 ? CGFloat(item.count) / CGFloat(stats.totalCount) : 0
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor.opacity(0.8))
                            .frame(width: max(4, geo.size.width * ratio))
                    }
                    .frame(height: 10)
                    Text("\(item.count)").font(.caption2).foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                }
            }
        }
    }
}
