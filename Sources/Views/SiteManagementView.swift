import SwiftUI

/// 对应 FongMi 的站点管理：显示/隐藏订阅内的站点。
struct SiteManagementView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("arcane.siteDeleteEnabled.v1") private var deleteEnabled = false
    @State private var showRestoreConfirm = false

    var body: some View {
        List {
            Section {
                ForEach(appState.allSites) { site in
                    HStack(spacing: 6) {
                        Toggle(isOn: Binding(
                            get: { appState.isSiteEnabled(site) },
                            set: { _ in appState.toggleSite(site) }
                        )) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(site.name).font(.subheadline)
                                    Text(site.isCms ? "采集" : "爬虫")
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(site.isCms ? Color.accentColor.opacity(0.2) : Color(uiColor: .tertiarySystemFill))
                                        .clipShape(Capsule())
                                }
                                Text(site.api.isEmpty ? site.key : site.api)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        if deleteEnabled {
                            Button {
                                appState.deleteSite(site)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .onDelete { offsets in
                    for idx in offsets { appState.deleteSite(appState.allSites[idx]) }
                }
            } header: {
                Text("站点开关（共 \(appState.allSites.count) 个，至少保留 1 个）")
            }
            Section {
                Toggle("允许删除站点（长按删除）", isOn: $deleteEnabled)
                if !appState.deletedSiteKeys.isEmpty {
                    Button("恢复全部已删除站点（\(appState.deletedSiteKeys.count)）") { showRestoreConfirm = true }
                }
            } footer: {
                Text("开启后站点行出现删除按钮，也可左滑删除；删除只影响本机显示，不修改订阅源数据；更新该订阅后会回来，未更新的订阅保持隐藏。")
            }
        }
        .navigationTitle("站点管理")
        .frostedConfirm(
            isPresented: $showRestoreConfirm,
            title: "恢复全部已删除站点？",
            message: "只恢复当前订阅删除的站点，其它订阅保持不变。",
            confirmTitle: "恢复",
            onConfirm: { appState.restoreDeletedSites() }
        )
    }
}
