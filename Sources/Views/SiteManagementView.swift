import SwiftUI

/// 对应 FongMi 的站点管理：显示/隐藏订阅内的站点。
struct SiteManagementView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            Section {
                ForEach(appState.allSites) { site in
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
                }
            } header: {
                Text("站点开关（共 \(appState.allSites.count) 个，至少保留 1 个）")
            }
        }
        .navigationTitle("站点管理")
    }
}
