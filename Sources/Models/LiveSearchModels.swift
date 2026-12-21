import Foundation

/// 直播频道搜索与分组（对应 `LiveScreensKt` 的「搜索直播源 / 解锁直播分组」）。
enum LiveSearchTools {
    /// 按关键字搜索频道（名称/分组/URL 匹配，不区分大小写）。
    static func search(_ channels: [LiveChannel], keyword: String) -> [LiveChannel] {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !k.isEmpty else { return channels }
        return channels.filter {
            $0.name.lowercased().contains(k) || $0.group.lowercased().contains(k) || $0.url.lowercased().contains(k)
        }
    }

    /// 分组名称列表（去重、排序，未分组排最后）。
    static func groups(_ channels: [LiveChannel]) -> [String] {
        let names = Set(channels.map { $0.group.isEmpty ? "未分组" : $0.group })
        return names.sorted { a, b in
            if a == "未分组" { return false }
            if b == "未分组" { return true }
            return a.localizedCompare(b) == .orderedAscending
        }
    }

    /// 按分组过滤频道。
    static func inGroup(_ channels: [LiveChannel], group: String) -> [LiveChannel] {
        if group == "未分组" || group.isEmpty {
            return channels.filter { $0.group.isEmpty }
        }
        return channels.filter { $0.group == group }
    }

    /// 分组锁定：受密码保护的分组（名称含「锁/付费/VIP」）默认隐藏，解锁后可见。
    static func isLockedGroup(_ group: String) -> Bool {
        let g = group.lowercased()
        return g.contains("锁") || g.contains("付费") || g.contains("vip") || g.contains("lock")
    }

    static func unlockedGroups(_ channels: [LiveChannel], unlocked: Set<String>) -> [LiveChannel] {
        channels.filter { ch in
            let g = ch.group.isEmpty ? "未分组" : ch.group
            return !isLockedGroup(g) || unlocked.contains(g)
        }
    }
}

/// 分组解锁持久化。
enum LiveGroupLockStore {
    static let key = "arcane.liveUnlockedGroups.v1"

    static var unlocked: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: key) }
    }

    static func verify(password: String, forGroup group: String) -> Bool {
        // 简单口令：分组名字符 ascii 尾数 + 固定盐（本地演示用，实际应由源站提供）
        var digits = ""
        for scalar in group.unicodeScalars {
            digits += String(scalar.value % 10)
        }
        let expected = digits + "2026"
        return password == expected
    }
}
