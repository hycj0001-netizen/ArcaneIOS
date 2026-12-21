import SwiftUI
import AVKit

struct LiveView: View {
    @EnvironmentObject private var appState: AppState
    @State private var channelKeyword = ""
    @State private var selectedGroup: String?
    @State private var unlockedGroups: Set<String> = LiveGroupLockStore.unlocked
    @State private var lockPromptGroup: String?
    @State private var lockPassword = ""
    @State private var lockError: String?

    var body: some View {
        NavigationStack {
            Group {
                if appState.config == nil && appState.liveSubscriptions.isEmpty {
                    hint("先在「我的 → 订阅管理」添加订阅，或点右上角 ⚙ 添加直播订阅")
                } else if (appState.config?.lives.isEmpty ?? true) && appState.liveSubscriptions.isEmpty {
                    hint("当前订阅没有直播源（lives 为空），可点右上角 ⚙ 添加自定义直播订阅")
                } else {
                    content
                }
            }
            .navigationTitle("直播")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        LiveManagementView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
        }
    }

    private func hint(_ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "tv")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var content: some View {
        VStack(spacing: 0) {
            liveSourceStrip
            switch appState.liveState {
            case .idle:
                hint("点上面的直播源加载频道")
            case .loading:
                ProgressView("正在加载直播源…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded:
                channelList
            }
        }
    }

    private var liveSourceStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(appState.config?.lives ?? []) { live in
                    Button {
                        Task { await appState.loadLive(live) }
                    } label: {
                        Text(live.name)
                            .font(.subheadline)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(live.name == appState.activeLiveName ? Color.accentColor.opacity(0.22) : Color(uiColor: .secondarySystemBackground))
                            .foregroundStyle(live.name == appState.activeLiveName ? Color.accentColor : Color.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    private var channelList: some View {
        // 先按解锁状态过滤，再搜索，再按分组过滤
        let visible = LiveSearchTools.unlockedGroups(appState.liveChannels, unlocked: unlockedGroups)
        let searched = LiveSearchTools.search(visible, keyword: channelKeyword)
        let filtered = selectedGroup.map { LiveSearchTools.inGroup(searched, group: $0) } ?? searched
        let groupKeys = LiveSearchTools.groups(filtered)
        let grouped = Dictionary(grouping: filtered, by: { $0.group.isEmpty ? "未分组" : $0.group })
        return List {
            if appState.liveChannels.count > 300 {
                Text("共 \(appState.liveChannels.count) 个频道，按分组/搜索筛选")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if appState.epgLoading {
                HStack(spacing: 6) { ProgressView(); Text("正在读取节目单…").font(.caption).foregroundStyle(.secondary) }
            } else if let err = appState.epgError {
                Text(err).font(.caption).foregroundStyle(.orange)
            } else if !appState.epg.isEmpty {
                Text("节目单已加载：\(appState.epg.count) 个频道").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(groupKeys, id: \.self) { key in
                Section(key) {
                    ForEach(grouped[key] ?? []) { channel in
                        NavigationLink {
                            LivePlayerView(channel: channel)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(channel.name).font(.subheadline)
                                if let current = EpgParser.currentProgram(channelName: channel.name, from: appState.epg) {
                                    Text("正在播放：\(current.title)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $channelKeyword, prompt: "搜索频道名/分组/地址")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("全部分组") { selectedGroup = nil }
                    ForEach(LiveSearchTools.groups(visible), id: \.self) { g in
                        Button {
                            if LiveSearchTools.isLockedGroup(g), !unlockedGroups.contains(g) {
                                lockPromptGroup = g
                            } else {
                                selectedGroup = g
                            }
                        } label: {
                            Text(g + (LiveSearchTools.isLockedGroup(g) && !unlockedGroups.contains(g) ? " 🔒" : "") + (selectedGroup == g ? " ✓" : ""))
                        }
                    }
                } label: {
                    Image(systemName: "folder")
                }
            }
        }
        .alert("解锁分组", isPresented: Binding(
            get: { lockPromptGroup != nil },
            set: { if !$0 { lockPromptGroup = nil } }
        )) {
            TextField("密码", text: $lockPassword)
            Button("解锁") {
                if let g = lockPromptGroup, LiveGroupLockStore.verify(password: lockPassword, forGroup: g) {
                    unlockedGroups.insert(g)
                    LiveGroupLockStore.unlocked = unlockedGroups
                    selectedGroup = g
                    lockError = nil
                } else {
                    lockError = "密码错误"
                }
                lockPassword = ""
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(lockError ?? "输入该分组的解锁密码")
        }
    }
}

struct LivePlayerView: View {
    let channel: LiveChannel
    @EnvironmentObject private var appState: AppState
    @StateObject private var controller = PlayerController()
    @State private var showEpg = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AVPlayerViewControllerRepresentable(player: controller.player)
                .ignoresSafeArea()
            if let error = controller.errorText {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .padding()
                .background(Color.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showEpg = true
                } label: {
                    Image(systemName: "list.bullet.rectangle")
                }
                .disabled(epgPrograms.isEmpty)
            }
        }
        .sheet(isPresented: $showEpg) {
            EpgSheet(channelName: channel.name, programs: epgPrograms)
        }
        .onAppear {
            controller.loadLive(urlString: channel.url)
        }
        .onDisappear {
            controller.stop()
        }
    }

    private var epgPrograms: [EpgProgram] {
        guard let key = EpgParser.matchChannel(channelName: channel.name, in: appState.epg) else { return [] }
        return appState.epg[key] ?? []
    }
}

/// 节目单面板（对应 `LiveScreensKt` 的「节目单」）。
struct EpgSheet: View {
    let channelName: String
    let programs: [EpgProgram]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if programs.isEmpty {
                    Text("暂无节目信息").foregroundStyle(.secondary)
                }
                ForEach(Array(programs.enumerated()), id: \.offset) { _, p in
                    let isNow = p.start <= Date() && Date() < p.end
                    HStack {
                        Text("\(EpgParser.formatTime(p.start)) - \(EpgParser.formatTime(p.end))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 96, alignment: .leading)
                        Text(p.title).font(.subheadline)
                        Spacer()
                        if isNow {
                            Text("正在播出").font(.caption2).foregroundStyle(Color.accentColor)
                        }
                    }
                    .listRowBackground(isNow ? Color.accentColor.opacity(0.12) : nil)
                }
            }
            .navigationTitle("\(channelName) · 节目单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}
