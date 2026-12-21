import SwiftUI
import UIKit

/// 线路徽章包设置（对应 `BadgeSeed` / `MediaBadgeStore` 的 packs / size-percent / 每包修改订阅）。
struct BadgePackSettingsView: View {
    @AppStorage(BadgePackStore.activePackKey) private var activePackID: String = BadgePackCatalog.defaultPackID
    @AppStorage(BadgePackStore.sizeKey) private var sizeScale: Double = BadgePackStore.defaultSizeScale

    @State private var editingPack: BadgePackDescriptor?
    @State private var editURL: String = ""
    @State private var editStatus: String = ""
    @State private var downloading = false
    @State private var previewLine: String = "4K HDR 杜比视界"

    var body: some View {
        List {
            Section {
                HStack {
                    Text("徽章大小")
                    Slider(value: $sizeScale, in: BadgePackStore.sizeRange, step: 0.05)
                    Text("\(Int((sizeScale * 100).rounded()))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
                ForEach(BadgePackCatalog.builtin) { pack in
                    Button {
                        activePackID = pack.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.name).foregroundStyle(.primary)
                                Text(pack.title).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if activePackID == pack.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("启用的徽章包（默认 Gold）")
            } footer: {
                Text("线路徽章显示在详情页线路选择下方与播放源名称后；没有本地图标的自定义订阅规则退回文字胶囊。")
                    .font(.caption2)
            }

            Section("各包订阅（可查看并修改已存地址）") {
                ForEach(BadgePackCatalog.builtin) { pack in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pack.name).font(.subheadline)
                            Text(BadgePackStore.subscriptionURL(for: pack.id))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("修改订阅") { beginEdit(pack) }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                }
            }

            Section {
                TextField("输入线路名预览", text: $previewLine)
                    .font(.caption)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                HStack(spacing: 6) {
                    Text("命中：").font(.caption).foregroundStyle(.secondary)
                    LineBadgePackView(lineName: previewLine)
                }
            } header: {
                Text("预览")
            } footer: {
                Text("分辨率徽章只认线路名里显式写出的分辨率：例如「720P」不会被 4K 规则误标。徽章包与规则来自 APK 内置离线资产。")
                    .font(.caption2)
            }
        }
        .navigationTitle("线路徽章包")
        .sheet(item: $editingPack) { pack in
            NavigationStack {
                Form {
                    Section("订阅地址") {
                        TextField("https://.../pack.json", text: $editURL)
                            .font(.caption)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Text("留空并保存即恢复内置默认地址。下载成功后规则写入本地缓存，优先于内置离线规则；失败时保留原有规则。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("内置默认：\(pack.subscriptionURL)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Section("操作") {
                        Button {
                            BadgePackStore.setSubscriptionURL(editURL, for: pack.id)
                            editURL = BadgePackStore.subscriptionURL(for: pack.id)
                            editStatus = "已保存订阅地址"
                        } label: {
                            Label("保存地址", systemImage: "square.and.arrow.down")
                        }
                        Button {
                            Task { await download(pack) }
                        } label: {
                            HStack(spacing: 6) {
                                if downloading { ProgressView() }
                                Label("重新下载", systemImage: "arrow.down.circle")
                            }
                        }
                        .disabled(downloading)
                        Button(role: .destructive) {
                            BadgePackStore.resetToBuiltin(packID: pack.id)
                            editStatus = "已删除下载缓存，使用内置离线规则"
                            activePackID = pack.id
                        } label: {
                            Label("恢复内置离线规则", systemImage: "arrow.counterclockwise")
                        }
                        if !editStatus.isEmpty {
                            Text(editStatus).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle("修改订阅 · \(pack.name)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { editingPack = nil }
                    }
                }
            }
        }
    }

    private func beginEdit(_ pack: BadgePackDescriptor) {
        editingPack = pack
        editURL = BadgePackStore.subscriptionURL(for: pack.id)
        editStatus = ""
        downloading = false
    }

    @MainActor
    private func download(_ pack: BadgePackDescriptor) async {
        downloading = true
        editStatus = "正在下载…"
        do {
            let savedURL = editURL
            BadgePackStore.setSubscriptionURL(savedURL, for: pack.id)
            let packData = try await BadgePackService.fetchPack(urlString: BadgePackStore.subscriptionURL(for: pack.id), packID: pack.id)
            let enabled = packData.filters.filter { $0.isEnabled }.count
            activePackID = pack.id
            editStatus = "下载成功：\(packData.filters.count) 条规则（\(enabled) 条启用），已启用该包"
        } catch {
            editStatus = "下载失败：\(error.localizedDescription)"
        }
        downloading = false
    }
}

/// 线路徽章展示：优先显示徽章包里的本地图标（随徽章大小缩放），没有图标时退回文字胶囊。
struct LineBadgePackView: View {
    let lineName: String
    var maxCount: Int = 2

    @AppStorage(BadgePackStore.activePackKey) private var activePackID: String = BadgePackCatalog.defaultPackID
    @AppStorage(BadgePackStore.sizeKey) private var sizeScale: Double = BadgePackStore.defaultSizeScale

    private var rules: [BadgePackRule] {
        BadgePackStore.badges(for: lineName, packID: activePackID, max: maxCount)
    }

    var body: some View {
        let matched = rules
        if !matched.isEmpty {
            HStack(spacing: 4) {
                ForEach(matched) { rule in
                    badgeView(rule)
                }
            }
        }
    }

    @ViewBuilder
    private func badgeView(_ rule: BadgePackRule) -> some View {
        if let path = BadgePackStore.iconPath(packID: activePackID, ruleID: rule.id),
           let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(height: max(12, 30 * sizeScale))
                .accessibilityLabel(Text(rule.name))
        } else {
            Text(rule.name)
                .font(.system(size: max(9, 13 * sizeScale), weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(ruleColor(rule))
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .accessibilityLabel(Text(rule.name))
        }
    }

    /// 规则 tagColor（#RRGGBB 或 #AARRGGBB）；全透明时退回深灰底保证白字可读。
    private func ruleColor(_ rule: BadgePackRule) -> Color {
        var hex = (rule.tagColor ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if hex.count == 6 { hex = "FF" + hex }
        guard hex.count == 8, let value = UInt32(hex, radix: 16) else { return Color.gray }
        let alpha = Double((value >> 24) & 0xFF) / 255.0
        if alpha < 0.05 { return Color(red: 0.25, green: 0.25, blue: 0.28) }
        return Color(.sRGB,
                     red: Double((value >> 16) & 0xFF) / 255.0,
                     green: Double((value >> 8) & 0xFF) / 255.0,
                     blue: Double(value & 0xFF) / 255.0,
                     opacity: alpha)
    }
}
