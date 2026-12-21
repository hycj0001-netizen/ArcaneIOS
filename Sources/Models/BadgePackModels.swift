import Foundation

// MARK: - 数据结构（对应 Android `MediaBadgeStore` 的 BadgePack / BadgeRule，以及 modfix `BadgeSeed`）

/// 徽章包分组（resolution / hdr / audio…）。
struct BadgePackGroup: Codable, Hashable {
    let id: String
    let name: String
    let color: String?
    let borderColor: String?
    let isExpanded: Bool?
}

/// 单条徽章规则：`pattern` 是对线路名/标题的正则，命中后展示对应图标。
struct BadgePackRule: Codable, Identifiable, Hashable {
    let id: String
    let groupId: String?
    let name: String
    let pattern: String
    let imageURL: String?
    let tagColor: String?
    let borderColor: String?
    let textColor: String?
    let tagStyle: String?
    let isEnabled: Bool
    let type: String?
}

/// 一个徽章包（APK 内的 xx.json）。
struct BadgePack: Codable {
    let groups: [BadgePackGroup]
    let filters: [BadgePackRule]
}

/// 内置徽章包描述（对应 `BadgeSeed.PACKS`：id、名称、订阅地址、规则文件、图标目录）。
struct BadgePackDescriptor: Identifiable, Hashable {
    let id: String
    let name: String
    let title: String
    let subscriptionURL: String
    let jsonPath: String
    let iconDirectory: String
}

/// 解码入口（可单测）。
enum BadgePackCodec {
    static func decode(_ data: Data) throws -> BadgePack {
        try JSONDecoder().decode(BadgePack.self, from: data)
    }

    /// icon-map.json：packId -> ruleId -> 相对 badge-builtin/ 的图标路径。
    static func iconMap(from data: Data) throws -> [String: [String: String]] {
        try JSONDecoder().decode([String: [String: String]].self, from: data)
    }
}

// MARK: - 内置徽章包目录

enum BadgePackCatalog {
    /// 顺序按用户规格：Gold 第一（默认启用）、Obsidian 第二、其余依次；内容与 APK `assets/badge-builtin` 一致。
    static let builtin: [BadgePackDescriptor] = [
        BadgePackDescriptor(
            id: "xp-f830", name: "Gold", title: "内置徽章包 · Gold",
            subscriptionURL: "https://xperience-app.com/badges/f830e0ea-e943-4c47-9ea4-320c08902060.json",
            jsonPath: "packs/xp-f830.json", iconDirectory: "icons-xp-f830"),
        BadgePackDescriptor(
            id: "obsidian", name: "Obsidian", title: "内置徽章包 · Obsidian",
            subscriptionURL: "https://raw.githubusercontent.com/jyotiprakash101/nuvio-badge-kit/main/obsidian.json",
            jsonPath: "packs/obsidian.json", iconDirectory: "icons-obsidian"),
        BadgePackDescriptor(
            id: "glow", name: "Glow Bar", title: "内置徽章包 · Glow Bar",
            subscriptionURL: "https://raw.githubusercontent.com/farizmohd70/FR-Badges/main/badges-glow-bar.json",
            jsonPath: "glow.json", iconDirectory: "icons"),
        BadgePackDescriptor(
            id: "xp-f4f7", name: "Elite", title: "内置徽章包 · Elite",
            subscriptionURL: "https://xperience-app.com/badges/f4f7d4b4-a432-403f-be8e-db1718ba3993.json",
            jsonPath: "packs/xp-f4f7.json", iconDirectory: "icons-xp-f4f7"),
        BadgePackDescriptor(
            id: "xp-1e22", name: "VoidXO Tinted", title: "内置徽章包 · VoidXO Tinted",
            subscriptionURL: "https://xperience-app.com/badges/1e22f204-70f9-4342-a730-71f8ac2dd870.json",
            jsonPath: "packs/xp-1e22.json", iconDirectory: "icons-xp-1e22"),
    ]

    /// 默认徽章包：Gold。
    static let defaultPackID = "xp-f830"

    static func descriptor(for id: String) -> BadgePackDescriptor? {
        builtin.first { $0.id == id }
    }
}

// MARK: - 匹配引擎

private final class BadgeRegexCache {
    static let shared = BadgeRegexCache()
    private let lock = NSLock()
    private var cache: [String: NSRegularExpression] = [:]

    func regex(_ pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[pattern] { return cached }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        cache[pattern] = regex
        return regex
    }
}

/// 线路名 → 命中徽章（对应 `LineBadge` / `LineBadgeText` 的规则匹配部分）。
enum BadgePackMatcher {
    /// 从线路名里提取显式分辨率（数字 + 4k/8k/2k/fhd/qhd/uhd），小写。
    /// 用 ASCII 字母数字边界而不是 `\b`，保证「超清4K」「4K修复版」这类中文紧邻写法也能识别。
    static func explicitResolutions(in lineName: String) -> Set<String> {
        let tokens: [(String, String)] = [
            ("4320p", "8k"), ("8k", "8k"),
            ("2160p", "4k"), ("4k", "4k"), ("uhd", "4k"),
            ("1440p", "1440p"), ("2k", "1440p"), ("qhd", "1440p"),
            ("1080p", "1080p"), ("fhd", "1080p"),
            ("720p", "720p"),
            ("576p", "576p"),
            ("480p", "480p"),
            ("360p", "360p"),
            ("240p", "low"), ("144p", "low"),
        ]
        let lower = lineName.lowercased()
        // 词表只含小写字母和数字，直接用 | 连接即可，无需转义。
        let pattern = "(?<![0-9a-z])(?:" + tokens.map { $0.0 }.joined(separator: "|") + ")(?![0-9a-z])"
        guard let regex = BadgeRegexCache.shared.regex(pattern) else { return [] }
        let ns = lower as NSString
        var out = Set<String>()
        let lookup = Dictionary(uniqueKeysWithValues: tokens)
        regex.enumerateMatches(in: lower, options: [], range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match = match, match.range.location != NSNotFound else { return }
            let token = ns.substring(with: match.range)
            if let res = lookup[token] { out.insert(res) }
        }
        return out
    }

    /// 规则自身声称的分辨率（仅用于分辨率分组里的纠错判断）。
    static func claimedResolution(of rule: BadgePackRule) -> String? {
        let text = (rule.name + " " + rule.id).lowercased()
        if text.contains("8k") || text.contains("4320") { return "8k" }
        if text.contains("4k") || text.contains("2160") || text.contains("uhd") { return "4k" }
        if text.contains("1440") || text.contains("2k") || text.contains("qhd") { return "1440p" }
        if text.contains("1080") || text.contains("fhd") { return "1080p" }
        if text.contains("720") { return "720p" }
        if text.contains("576") { return "576p" }
        if text.contains("480") { return "480p" }
        if text.contains("360") { return "360p" }
        if text.contains("240") || text.contains("144") || text.contains("lowres") || text.contains("low res") || text.contains("low-res") { return "low" }
        return nil
    }

    /// 分组是否是分辨率分组（组名含 resolution，或已知 id：resolution / gr / g-res）。
    static func isResolutionGroup(id: String?, name: String?) -> Bool {
        if let name = name?.lowercased(), name.contains("resolution") { return true }
        let gid = (id ?? "").lowercased()
        return gid == "resolution" || gid == "gr" || gid == "g-res"
    }

    private static func groupPriority(id: String?, name: String?) -> Int {
        if isResolutionGroup(id: id, name: name) { return 0 }
        let n = (name ?? "").lowercased()
        let gid = (id ?? "").lowercased()
        if n.contains("hdr") || n.contains("dynamic") || n.contains("colour") || n.contains("color") || gid == "g-rng" || gid == "dynamic-range" { return 1 }
        return 2
    }

    /// 在一个徽章包里匹配线路名，返回最多 `max` 条规则。
    /// - 只考虑 `isEnabled` 的规则；
    /// - 分辨率分组的规则若与线路名里显式写出的分辨率冲突则跳过（修「720 线路错显 4K」）；
    /// - 排序：分辨率徽章最优先，其次 HDR/动态范围，其余按包内顺序（同分保持稳定）。
    static func match(_ lineName: String, pack: BadgePack, max: Int = 2) -> [BadgePackRule] {
        guard max > 0, !lineName.isEmpty else { return [] }
        let groupNames = Dictionary(uniqueKeysWithValues: pack.groups.map { ($0.id, $0.name) })
        let named = explicitResolutions(in: lineName)
        let ns = lineName as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        var hits: [(rule: BadgePackRule, index: Int, priority: Int)] = []

        for (index, rule) in pack.filters.enumerated() {
            guard rule.isEnabled else { continue }
            let groupName = rule.groupId.flatMap { groupNames[$0] }
            if isResolutionGroup(id: rule.groupId, name: groupName), !named.isEmpty {
                // 线路名显式写了一个分辨率：只接受声称同一分辨率的规则；
                // 同时写了多个（如「720P 4K修复版」）则分辨率徽章一律不出，宁缺勿错。
                guard named.count == 1, let claimed = claimedResolution(of: rule), named.contains(claimed) else { continue }
            }
            guard let regex = BadgeRegexCache.shared.regex(rule.pattern),
                  regex.firstMatch(in: lineName, options: [], range: fullRange) != nil else { continue }
            hits.append((rule, index, groupPriority(id: rule.groupId, name: groupName)))
        }

        return hits
            .sorted { a, b in
                if a.priority != b.priority { return a.priority < b.priority }
                return a.index < b.index
            }
            .prefix(max)
            .map { $0.rule }
    }

    static func primary(_ lineName: String, pack: BadgePack) -> BadgePackRule? {
        match(lineName, pack: pack, max: 1).first
    }

    /// 命中徽章的文字标签（没有命中返回空串）。
    static func label(_ lineName: String, pack: BadgePack, max: Int = 2) -> String {
        match(lineName, pack: pack, max: max).map { $0.name }.joined(separator: " ")
    }
}

// MARK: - 存储

/// 徽章包偏好与资源读取。
/// - 选中的包：`arcane.mod.line_badge_pack`（默认 Gold）
/// - 大小：`arcane.mod.line_badge_size`（默认 0.6，范围 0.3...1.0）
/// - 每包订阅地址覆盖：`arcane.mod.line_badge_urls`（[packId: URL]）
enum BadgePackStore {
    static let activePackKey = "arcane.mod.line_badge_pack"
    static let sizeKey = "arcane.mod.line_badge_size"
    static let urlOverrideKey = "arcane.mod.line_badge_urls"
    static let defaultSizeScale: Double = 0.6
    static let sizeRange: ClosedRange<Double> = 0.3...1.0

    /// 已下载的徽章包缓存（Application Support/badge-packs/<id>.json），优先于内置规则。
    static func cachedPackFileURL(for packID: String) -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent("badge-packs", isDirectory: true).appendingPathComponent("\(packID).json")
    }

    static var activePackID: String {
        get { UserDefaults.standard.string(forKey: activePackKey) ?? BadgePackCatalog.defaultPackID }
        set { UserDefaults.standard.set(newValue, forKey: activePackKey) }
    }

    static var badgeSizeScale: Double {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: sizeKey) != nil else { return defaultSizeScale }
            return min(sizeRange.upperBound, max(sizeRange.lowerBound, d.double(forKey: sizeKey)))
        }
        set { UserDefaults.standard.set(min(sizeRange.upperBound, max(sizeRange.lowerBound, newValue)), forKey: sizeKey) }
    }

    static func urlOverrides() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: urlOverrideKey) as? [String: String]) ?? [:]
    }

    /// 当前生效的订阅地址：用户覆盖优先，否则用内置默认地址。
    static func subscriptionURL(for packID: String) -> String {
        if let custom = urlOverrides()[packID], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return custom }
        return BadgePackCatalog.descriptor(for: packID)?.subscriptionURL ?? ""
    }

    /// 传空串表示恢复默认地址。
    static func setSubscriptionURL(_ url: String, for packID: String) {
        var map = urlOverrides()
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { map.removeValue(forKey: packID) } else { map[packID] = trimmed }
        UserDefaults.standard.set(map, forKey: urlOverrideKey)
    }

    static func loadPack(at url: URL) -> BadgePack? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? BadgePackCodec.decode(data)
    }

    /// 内置离线规则（bundle 内 folder reference：badge-builtin/）。
    static func loadBuiltin(packID: String) -> BadgePack? {
        guard let descriptor = BadgePackCatalog.descriptor(for: packID),
              let root = Bundle.main.url(forResource: "badge-builtin", withExtension: nil) else { return nil }
        let url = root.appendingPathComponent(descriptor.jsonPath)
        guard let data = try? Data(contentsOf: url), let pack = try? BadgePackCodec.decode(data), !pack.filters.isEmpty else { return nil }
        return pack
    }

    static func loadCached(packID: String) -> BadgePack? {
        guard let url = cachedPackFileURL(for: packID) else { return nil }
        return loadPack(at: url)
    }

    /// 优先已下载缓存，否则内置离线规则。
    static func loadPack(packID: String) -> BadgePack? {
        loadCached(packID: packID) ?? loadBuiltin(packID: packID)
    }

    /// 保存下载的规则集（先校验能解析且非空），成功返回已解析的包。
    @discardableResult
    static func saveDownloadedPack(packID: String, data: Data) -> BadgePack? {
        guard let pack = try? BadgePackCodec.decode(data), !pack.filters.isEmpty else { return nil }
        guard let url = cachedPackFileURL(for: packID) else { return nil }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return pack
        } catch {
            return nil
        }
    }

    /// 删除已下载缓存，回到内置离线规则。
    static func resetToBuiltin(packID: String) {
        guard let url = cachedPackFileURL(for: packID) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// 内置图标映射（bundle 内 badge-builtin/icon-map.json）：packId -> ruleId -> 相对路径。
    static let builtinIconMap: [String: [String: String]] = {
        guard let root = Bundle.main.url(forResource: "badge-builtin", withExtension: nil),
              let data = try? Data(contentsOf: root.appendingPathComponent("icon-map.json")),
              let map = try? BadgePackCodec.iconMap(from: data) else { return [:] }
        return map
    }()

    /// 命中的本地图标绝对路径；没有对应图标返回 nil（调用方退回文字胶囊）。
    static func iconPath(packID: String, ruleID: String) -> String? {
        guard let rel = builtinIconMap[packID]?[ruleID],
              let root = Bundle.main.url(forResource: "badge-builtin", withExtension: nil) else { return nil }
        let path = root.appendingPathComponent(rel).path
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    /// 指定包匹配线路名。
    static func badges(for lineName: String, packID: String, max: Int = 2) -> [BadgePackRule] {
        guard !lineName.isEmpty, let pack = loadPack(packID: packID) else { return [] }
        return BadgePackMatcher.match(lineName, pack: pack, max: max)
    }

    /// 当前启用包匹配线路名。
    static func badges(for lineName: String, max: Int = 2) -> [BadgePackRule] {
        badges(for: lineName, packID: activePackID, max: max)
    }

    /// 当前启用包的线路徽章文字（无命中返回空串）。
    static func badgeLabel(for lineName: String) -> String {
        badges(for: lineName).map { $0.name }.joined(separator: " ")
    }
}
