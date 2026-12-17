import SwiftUI

/// 直播订阅管理（对应 `LiveScreensKt` 的「直播管理 / 直播订阅」）。
struct LiveManagementView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showAdd = false
    @State private var name = ""
    @State private var url = ""
    @State private var errorText: String?

    var body: some View {
        List {
            Section("当前订阅的直播源") {
                let lives = appState.config?.lives ?? []
                if lives.isEmpty {
                    Text("当前点播订阅没有直播源").foregroundStyle(.secondary)
                }
                ForEach(lives) { live in
                    Button {
                        Task { await appState.loadLive(live) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(live.name).font(.subheadline).foregroundStyle(.primary)
                            Text(live.url).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            Section {
                if appState.liveSubscriptions.isEmpty {
                    Text("还没有自定义直播订阅").foregroundStyle(.secondary)
                }
                ForEach(appState.liveSubscriptions) { sub in
                    Button {
                        Task { await appState.loadLiveSubscription(sub) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sub.name).font(.subheadline).foregroundStyle(.primary)
                            Text(sub.url).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete(perform: appState.removeLiveSubscription)
                Button {
                    showAdd = true
                } label: {
                    Label("添加直播订阅", systemImage: "plus")
                }
            } header: {
                Text("自定义直播订阅（M3U / TXT）")
            } footer: {
                Text("可填 HTTP/HTTPS 地址，或直接粘贴以 #EXTM3U / #genre# 开头的直播文本。")
            }
        }
        .navigationTitle("直播管理")
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                Form {
                    TextField("名称（可选）", text: $name)
                    TextField("直播源地址或 M3U/TXT 文本", text: $url, axis: .vertical)
                        .lineLimit(3...8)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if let e = errorText {
                        Text(e).font(.caption).foregroundStyle(.orange)
                    }
                }
                .navigationTitle("添加直播订阅")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false; errorText = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            if let err = appState.addLiveSubscription(name: name, url: url) {
                                errorText = err
                            } else {
                                name = ""; url = ""; errorText = nil; showAdd = false
                            }
                        }
                    }
                }
            }
        }
    }
}
