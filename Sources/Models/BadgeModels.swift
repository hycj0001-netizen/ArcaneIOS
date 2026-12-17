import Foundation

/// 媒体徽章（对应 `BadgeSeed` / `BadgeEdit` / `BadgeLabel` / `BadgeMod`）。
/// 原包用内置 badge-builtin JSON 资源给影片角标（如 4K、HDR、完结、独播）。
struct MediaBadge: Codable, Hashable, Identifiable {
    let id: String
    let label: String
    /// 匹配规则：片名或备注包含这些关键词之一即命中。
    let keywords: [String]
    let colorHex: String
}

enum BadgeStore {
    static let key = "arcane.badges.v1"

    /// 内置徽章种子（对应 BadgeSeed）。
    static let builtin: [MediaBadge] = [
        MediaBadge(id: "4k", label: "4K", keywords: ["4K", "2160P", "2160p"], colorHex: "E53935"),
        MediaBadge(id: "hdr", label: "HDR", keywords: ["HDR", "HDR10", "杜比视界", "Dolby Vision"], colorHex: "8E24AA"),
        MediaBadge(id: "bluray", label: "蓝光", keywords: ["蓝光", "BluRay", "BD"], colorHex: "1E88E5"),
        MediaBadge(id: "hd", label: "高清", keywords: ["HD", "1080P", "1080p"], colorHex: "00897B"),
        MediaBadge(id: "finished", label: "完结", keywords: ["完结", "全集", "已完结"], colorHex: "43A047"),
        MediaBadge(id: "exclusive", label: "独播", keywords: ["独播", "独家"], colorHex: "FB8C00"),
        MediaBadge(id: "updating", label: "更新中", keywords: ["更新至", "连载"], colorHex: "6D4C41")
    ]

    static func load() -> [MediaBadge] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([MediaBadge].self, from: data) else { return builtin }
        return saved
    }

    static func save(_ badges: [MediaBadge]) {
        if let data = try? JSONEncoder().encode(badges) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// 给影片匹配徽章（片名 + 备注命中关键词，最多返回 max 个）。
    static func badges(for video: CmsVideo, in badges: [MediaBadge] = builtin, max: Int = 2) -> [MediaBadge] {
        match(text: video.name + " " + video.remark, in: badges, max: max)
    }

    /// 纯逻辑：按文本匹配徽章（不依赖网络/存储，可测试）。
    static func match(text: String, in badges: [MediaBadge], max: Int = 2) -> [MediaBadge] {
        let upper = text.uppercased()
        var out: [MediaBadge] = []
        for b in badges {
            if b.keywords.contains(where: { upper.contains($0.uppercased()) }) {
                out.append(b)
                if out.count >= max { break }
            }
        }
        return out
    }

    /// 纯逻辑：新增/覆盖徽章。
    static func adding(_ badge: MediaBadge, to list: [MediaBadge]) -> [MediaBadge] {
        var copy = list.filter { $0.id != badge.id }
        copy.append(badge)
        return copy
    }

    /// 纯逻辑：按 id 移除徽章。
    static func removing(id: String, from list: [MediaBadge]) -> [MediaBadge] {
        list.filter { $0.id != id }
    }

    static func add(_ badge: MediaBadge) {
        save(adding(badge, to: load()))
    }

    static func remove(id: String) {
        save(removing(id: id, from: load()))
    }

    static func reset() {
        save(builtin)
    }
}

extension MediaBadge {
    /// 解析 #RRGGBB / RRGGBB 颜色。
    var color: (red: Double, green: Double, blue: Double) {
        var hex = colorHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if hex.count != 6 { hex = "888888" }
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        return (Double((value >> 16) & 0xFF) / 255.0, Double((value >> 8) & 0xFF) / 255.0, Double(value & 0xFF) / 255.0)
    }
}
