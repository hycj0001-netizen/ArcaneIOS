import SwiftUI
import AVKit

struct LiveView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationStack {
            Group {
                if appState.config == nil {
                    hint("先在「我的 → 订阅管理」添加订阅")
                } else if (appState.config?.lives.isEmpty ?? true) {
                    hint("当前订阅没有直播源（lives 为空）")
                } else {
                    content
                }
            }
            .navigationTitle("直播")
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
        let groups = Dictionary(grouping: appState.liveChannels, by: { $0.group.isEmpty ? "未分组" : $0.group })
        let keys = groups.keys.sorted { a, b in
            if a == "未分组" { return false }
            if b == "未分组" { return true }
            return a.localizedCompare(b) == .orderedAscending
        }
        return List {
            if appState.liveChannels.count > 300 {
                Text("共 \(appState.liveChannels.count) 个频道，向下滚动加载")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(keys, id: \.self) { key in
                Section(key) {
                    ForEach(groups[key] ?? []) { channel in
                        NavigationLink {
                            LivePlayerView(channel: channel)
                        } label: {
                            Text(channel.name).font(.subheadline)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }
}

struct LivePlayerView: View {
    let channel: LiveChannel
    @StateObject private var controller = PlayerController()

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
        .onAppear {
            controller.loadLive(urlString: channel.url)
        }
        .onDisappear {
            controller.stop()
        }
    }
}
