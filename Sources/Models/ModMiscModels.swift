import Foundation

/// 按订阅隔离的站点隐藏/删除名单（对应 `SiteDelete` + beta135「更新订阅恢复已删站点」）。
/// - 每个订阅各自维护被删站点 key；
/// - 更新某个订阅只清掉该订阅的名单，删掉的站点随更新回来；
/// - 其它未更新订阅的名单保持不变。
struct SubscriptionHiddenSites: Equatable, Codable {
    private(set) var bySubscription: [String: Set<String>] = [:]

    static let empty = SubscriptionHiddenSites()

    init() {}

    func hiddenKeys(for subscriptionID: String) -> Set<String> {
        bySubscription[subscriptionID] ?? []
    }

    func hiddenCount(for subscriptionID: String) -> Int {
        hiddenKeys(for: subscriptionID).count
    }

    mutating func delete(_ siteKey: String, for subscriptionID: String) {
        bySubscription[subscriptionID, default: []].insert(siteKey)
    }

    /// 手动「恢复全部已删除站点」：只针对当前订阅。
    mutating func restoreAll(for subscriptionID: String) {
        bySubscription.removeValue(forKey: subscriptionID)
    }

    /// 更新订阅成功：清掉该订阅的隐藏名单（删掉的站点回来），其它订阅不受影响。
    mutating func restoreOnUpdate(subscriptionID: String) {
        bySubscription.removeValue(forKey: subscriptionID)
    }

    /// 订阅被移除时清理它自己的名单。
    mutating func removeSubscription(_ subscriptionID: String) {
        bySubscription.removeValue(forKey: subscriptionID)
    }

    /// 旧版全局名单 → 归到当前订阅（一次性迁移）。
    static func migrated(legacyKeys: Set<String>, to subscriptionID: String?) -> SubscriptionHiddenSites {
        var sites = SubscriptionHiddenSites()
        if let id = subscriptionID, !legacyKeys.isEmpty {
            sites.bySubscription[id] = legacyKeys
        }
        return sites
    }
}

/// 站点删除（对应 `SiteDelete` / `arcane_site_delete`）：用户主动删除的站点 key，持久化。
enum SiteDeleteStore {
    /// 按订阅存放的删除名单（JSON：SubscriptionHiddenSites）。
    static let bySubscriptionKey = "arcane.siteDeletedBySub.v1"

    static func saveBySubscription(_ value: SubscriptionHiddenSites) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: bySubscriptionKey)
        }
    }

    static func loadBySubscription() -> SubscriptionHiddenSites? {
        guard let data = UserDefaults.standard.data(forKey: bySubscriptionKey),
              let value = try? JSONDecoder().decode(SubscriptionHiddenSites.self, from: data) else { return nil }
        return value
    }

    static let key = "arcane.siteDeleted.v1"
    static let enabledKey = "arcane.siteDeleteEnabled.v1"
    static let historyKey = "arcane.siteDeleteHistory.v1"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static func load() -> Set<String> {
        guard let arr = UserDefaults.standard.stringArray(forKey: key) else { return [] }
        return Set(arr)
    }

    static func save(_ keys: Set<String>) {
        UserDefaults.standard.set(Array(keys), forKey: key)
    }

    /// 记录一次删除（key, 时间），用于「恢复误删」。
    static func record(key: String) {
        var list = loadHistory()
        list.insert((key, Date()), at: 0)
        UserDefaults.standard.set(list.map { ["key": $0.0, "date": $0.1.timeIntervalSince1970] }, forKey: historyKey)
    }

    static func loadHistory() -> [(String, Date)] {
        guard let arr = UserDefaults.standard.array(forKey: historyKey) as? [[String: Any]] else { return [] }
        return arr.compactMap { d in
            guard let k = d["key"] as? String, let t = d["date"] as? TimeInterval else { return nil }
            return (k, Date(timeIntervalSince1970: t))
        }
    }
}

/// 首页长按删除站点的确认守卫（beta104/134）：只有开启删除开关且有当前订阅时才弹确认窗。
enum SiteDeleteGuard {
    static func canRequestDelete(deleteEnabled: Bool, hasActiveSubscription: Bool) -> Bool {
        deleteEnabled && hasActiveSubscription
    }

    static func confirmTitle(siteName: String) -> String {
        "删除站点「\(siteName)」？"
    }

    static func confirmMessage() -> String {
        "删除只影响本机显示，更新该订阅后会回来；其它订阅不受影响。"
    }
}

/// 线路探测（对应 `LineProbe`）：按线路名推断清晰度/协议，给出探测优先级与展示标签。
enum LineProbe {
    /// 线路质量评分（越大越优先）：4K > 蓝光 > 高清 > HLS > 普通。
    static func quality(_ lineName: String) -> Int {
        let n = lineName.lowercased()
        if n.contains("4k") || n.contains("2160") { return 100 }
        if n.contains("dovi") || n.contains("dv") { return 95 }
        if n.contains("hdr") { return 90 }
        if n.contains("蓝光") || n.contains("bd") || n.contains("1080") || n.contains("fhd") { return 80 }
        if n.contains("720") || n.contains("hd") { return 70 }
        if n.contains("m3u8") || n.contains("hls") { return 60 }
        if n.contains("mp4") { return 50 }
        if n.contains("网盘") { return 40 }
        return 30
    }

    /// 探测后按质量降序排列线路（稳定排序，质量相同保持原顺序）。
    static func sortedLines(_ lines: [String]) -> [String] {
        let indexed = lines.enumerated().map { (offset: $0.offset, element: $0.element) }
        return indexed.sorted { a, b in
            let qa = quality(a.element)
            let qb = quality(b.element)
            return qa == qb ? a.offset < b.offset : qa > qb
        }.map { $0.element }
    }

    /// 线路展示标签（在原有徽章基础上补充清晰度）。
    static func label(_ lineName: String) -> String {
        let q = quality(lineName)
        if q >= 100 { return "4K" }
        if q >= 95 { return "杜比视界" }
        if q >= 90 { return "HDR" }
        if q >= 80 { return "蓝光" }
        if q >= 70 { return "高清" }
        if q >= 60 { return "HLS" }
        if q >= 50 { return "MP4" }
        if q >= 40 { return "网盘" }
        return ""
    }
}

/// 更新日志（对应 `Changelog`）。
enum ChangelogStore {
    static let key = "arcane.changelogSeen.v1"

    static var seenVersion: String {
        get { UserDefaults.standard.string(forKey: key) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// iOS 版更新日志（按版本从新到旧）。
    static let entries: [(version: String, date: String, notes: [String])] = [
        ("1.0.60beta107", "2026-12-18", [
            "完整重写为 iOS 原生 SwiftUI 版，对齐 Android 版 49 个 modfix 类功能",
            "订阅解析（TVBox/FongMi JSON + base64 + header）、HTTP 采集源、csp_ 爬虫源 /rpc 路由",
            "首页轮播/追剧/历史/推荐排序、聚合搜索、详情选集/换线跟随、观看统计/备份/日志",
            "播放器：AVPlayer + MobileVLCKit 双内核、字幕音轨、倍速、跳过片头片尾、画中画、弹幕、锁屏",
            "下载中心、直播 EPG/节目单、网页主页、主题徽章、缓存管理"
        ]),
        ("1.0", "2026-12-10", ["初始版本：订阅 + 首页 + 搜索 + 播放"])
    ]

    static func hasNewVersion(current: String = "1.0.60beta107") -> Bool {
        seenVersion != current
    }
}

/// 应用自定义（对应 `AppCustom` 的 `custom_app_name`）。
enum AppCustomStore {
    static let nameKey = "arcane.customAppName.v1"

    static var displayName: String {
        get {
            let s = UserDefaults.standard.string(forKey: nameKey) ?? ""
            return s.isEmpty ? "Arcane" : s
        }
        set { UserDefaults.standard.set(newValue, forKey: nameKey) }
    }
}
