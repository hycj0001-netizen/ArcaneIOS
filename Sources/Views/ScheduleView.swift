import SwiftUI

/// 播出日历（对应 `WatchLibraryScreensKt` 的「播出日历 / 分集排期」）。
struct ScheduleView: View {
    @EnvironmentObject private var appState: AppState

    private var schedules: [EpisodeSchedule] {
        ScheduleTools.generate(for: appState.trackedShows)
    }

    private var groups: [(day: Date, items: [EpisodeSchedule])] {
        ScheduleTools.groupByDay(schedules)
    }

    var body: some View {
        List {
            if appState.trackedShows.isEmpty {
                Text("追剧后，这里根据片名的更新日推断播出排期").foregroundStyle(.secondary)
            } else if schedules.isEmpty {
                VStack(spacing: 8) {
                    Text("没有推断出排期").foregroundStyle(.secondary)
                    Text("片名备注含「每周五更新」等字样时，可推断未来 14 天的播出日。")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            } else {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    Section(Self.dayTitle(g.day)) {
                        ForEach(g.items) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.showName).font(.subheadline)
                                    Text(ScheduleTools.title(item)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(Self.time(item.airDate)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("播出日历")
    }

    static func dayTitle(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDateInToday(date) { return "今天" }
        if Calendar.current.isDateInTomorrow(date) { return "明天" }
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: date)
    }

    static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}
