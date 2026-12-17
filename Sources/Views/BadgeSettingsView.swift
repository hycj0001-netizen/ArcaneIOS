import SwiftUI

/// 媒体徽章管理（对应 `BadgeSeed` / `BadgeEdit` / `BadgeLabel` / `BadgeMod`）。
struct BadgeSettingsView: View {
    @State private var badges: [MediaBadge] = BadgeStore.load()
    @State private var showAdd = false
    @State private var label = ""
    @State private var keywords = ""
    @State private var colorHex = "E53935"

    var body: some View {
        List {
            Section("徽章规则（片名或备注命中关键词即显示）") {
                ForEach(badges) { badge in
                    HStack(spacing: 10) {
                        BadgeTag(badge: badge)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(badge.label).font(.subheadline)
                            Text(badge.keywords.joined(separator: " / ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button {
                            BadgeStore.remove(id: badge.id)
                            badges = BadgeStore.load()
                        } label: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Section {
                Button("添加徽章") { showAdd = true }
                Button("恢复默认徽章") {
                    BadgeStore.reset()
                    badges = BadgeStore.load()
                }
            }
        }
        .navigationTitle("媒体徽章")
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                Form {
                    TextField("徽章文字（如 4K）", text: $label)
                    TextField("关键词（逗号分隔）", text: $keywords)
                    TextField("颜色十六进制（如 E53935）", text: $colorHex)
                }
                .navigationTitle("添加徽章")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            let kws = keywords.components(separatedBy: CharacterSet(charactersIn: ",，/ "))
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            let name = label.trimmingCharacters(in: .whitespaces)
                            guard !name.isEmpty, !kws.isEmpty else { return }
                            BadgeStore.add(MediaBadge(id: "custom-\(name)", label: name, keywords: kws, colorHex: colorHex))
                            badges = BadgeStore.load()
                            label = ""; keywords = ""; colorHex = "E53935"
                            showAdd = false
                        }
                    }
                }
            }
        }
    }
}

/// 徽章标签视图。
struct BadgeTag: View {
    let badge: MediaBadge

    var body: some View {
        Text(badge.label)
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(red: badge.color.red, green: badge.color.green, blue: badge.color.blue))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

/// 影片卡片上的徽章叠加（取第一个命中徽章）。
struct VideoBadgesOverlay: View {
    let video: CmsVideo

    var body: some View {
        let badges = BadgeStore.badges(for: video, max: 2)
        if !badges.isEmpty {
            HStack(spacing: 3) {
                ForEach(badges) { BadgeTag(badge: $0) }
            }
        }
    }
}
