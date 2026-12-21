import SwiftUI

/// 下载中心（对应 `DownloadCenter`）。
struct DownloadCenterView: View {
    @EnvironmentObject private var downloads: DownloadManager

    var body: some View {
        List {
            if downloads.tasks.isEmpty {
                Text("还没有下载任务").foregroundStyle(.secondary)
            }
            ForEach(downloads.tasks) { item in
                DownloadRow(item: item)
            }
            .onDelete { offsets in
                for idx in offsets { downloads.remove(id: downloads.tasks[idx].id) }
            }
        }
        .navigationTitle("下载中心")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Toggle("仅 Wi-Fi 下载", isOn: Binding(
                        get: { downloads.wifiOnly },
                        set: { downloads.setWifiOnly($0) }
                    ))
                    Button(downloads.notificationsAuthorized ? "下载完成通知：已开启" : "开启下载完成通知") {
                        downloads.requestNotificationPermission()
                    }
                    Button("清除已完成") { downloads.removeCompleted() }
                    Button("清空全部", role: .destructive) { downloads.clearAll() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }
}

private struct DownloadRow: View {
    let item: DownloadTaskItem
    @EnvironmentObject private var downloads: DownloadManager

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.videoName).font(.subheadline).lineLimit(1)
                Text(item.episodeName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                statusBadge
            }
            if item.status == .downloading || item.status == .paused {
                ProgressView(value: item.progress)
                    .tint(item.status == .paused ? .orange : .accentColor)
                Text(item.progressText).font(.caption2).foregroundStyle(.secondary)
            } else if item.status == .completed {
                Text(item.progressText).font(.caption2).foregroundStyle(.secondary)
            }
            if let e = item.errorText {
                Text(e).font(.caption2).foregroundStyle(.orange).lineLimit(2)
            }
            HStack(spacing: 12) {
                switch item.status {
                case .downloading:
                    Button("暂停") { downloads.pause(id: item.id) }
                case .paused, .failed, .waiting:
                    Button("继续") { downloads.start(id: item.id) }
                case .completed:
                    if downloads.localURL(for: item) != nil {
                        NavigationLink {
                            LocalPlayerView(url: downloads.fileURL(for: item), title: item.videoName + " " + item.episodeName)
                        } label: {
                            Label("播放", systemImage: "play.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                    Button("删除") { downloads.remove(id: item.id) }
                }
                Spacer()
                Button("移除", role: .destructive) { downloads.remove(id: item.id) }
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    private var statusBadge: some View {
        let (text, color): (String, Color) = {
            switch item.status {
            case .waiting: return ("等待中", .secondary)
            case .downloading: return ("下载中", .accentColor)
            case .paused: return ("已暂停", .orange)
            case .completed: return ("已完成", .green)
            case .failed: return ("失败", .red)
            }
        }()
        return Text(text)
            .font(.caption2)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
    }
}
