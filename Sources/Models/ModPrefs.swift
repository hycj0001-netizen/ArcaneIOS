import Foundation

/// mod 层偏好（对应 `ModPrefs` 与 `LibraryScreensKt` 设置项）。
/// 所有字段持久化在 UserDefaults 的 `arcane.mod.*` 键下。
final class ModPrefs: ObservableObject {
    static let shared = ModPrefs()

    /// 进入详情页自动播放（`detail_autoplay`）。
    @Published var detailAutoPlay: Bool { didSet { save("detail_autoplay", detailAutoPlay) } }
    /// 详情页下滑小窗播放（`detail_pull_play`）。
    @Published var detailPullPlay: Bool { didSet { save("detail_pull_play", detailPullPlay) } }
    /// 精确搜索默认开启（`exact_search`）。
    @Published var exactSearch: Bool { didSet { save("exact_search", exactSearch) } }
    /// 播放器内核偏好（`player_kernel`：auto/native/vlc）。
    @Published var playerKernel: String { didSet { save("player_kernel", playerKernel) } }
    /// 选集列表模式（`episode_list_mode`：grid/list）。
    @Published var episodeListMode: String { didSet { save("episode_list_mode", episodeListMode) } }
    /// 预加载（`preload_master`）。
    @Published var preloadEnabled: Bool { didSet { save("preload_master", preloadEnabled) } }
    /// 长按倍速（播放器长按 2 倍速）。
    @Published var longPressSpeed: Bool { didSet { save("long_press_speed", longPressSpeed) } }
    /// 全局主题（`global_theme`：obsidian/light）。
    @Published var globalTheme: String { didSet { save("global_theme", globalTheme) } }
    /// 首页轮播高度百分比（`home_hero_height_percent`）。
    @Published var homeHeroHeightPercent: Double { didSet { save("home_hero_height_percent", homeHeroHeightPercent) } }
    /// 观看历史上限。
    @Published var historyLimit: Int { didSet { save("history_limit", historyLimit) } }
    /// 播完自动下一集。
    @Published var autoNextEpisode: Bool { didSet { save("auto_next_episode", autoNextEpisode) } }
    /// 跳过片头秒数（0 表示不跳过）。
    @Published var skipIntroSeconds: Int { didSet { save("skip_intro_seconds", skipIntroSeconds) } }
    /// 跳过片尾秒数（0 表示不跳过）。
    @Published var skipOutroSeconds: Int { didSet { save("skip_outro_seconds", skipOutroSeconds) } }
    /// 画面比例（fit/fill/stretch）。
    @Published var aspectMode: String { didSet { save("aspect_mode", aspectMode) } }
    /// 搜索并发站源数（2~12）。
    @Published var searchConcurrency: Int { didSet { save("search_concurrency", searchConcurrency) } }

    private init() {
        let d = UserDefaults.standard
        detailAutoPlay = d.bool(forKey: "arcane.mod.detail_autoplay")
        detailPullPlay = d.bool(forKey: "arcane.mod.detail_pull_play")
        exactSearch = d.bool(forKey: "arcane.mod.exact_search")
        playerKernel = d.string(forKey: "arcane.mod.player_kernel") ?? "auto"
        episodeListMode = d.string(forKey: "arcane.mod.episode_list_mode") ?? "grid"
        preloadEnabled = d.bool(forKey: "arcane.mod.preload_master")
        longPressSpeed = d.bool(forKey: "arcane.mod.long_press_speed")
        globalTheme = d.string(forKey: "arcane.mod.global_theme") ?? "obsidian"
        let h = d.double(forKey: "arcane.mod.home_hero_height_percent")
        homeHeroHeightPercent = h > 0 ? h : 42
        let hl = d.integer(forKey: "arcane.mod.history_limit")
        historyLimit = hl > 0 ? hl : 100
        if d.object(forKey: "arcane.mod.auto_next_episode") != nil {
            autoNextEpisode = d.bool(forKey: "arcane.mod.auto_next_episode")
        } else {
            autoNextEpisode = true
        }
        skipIntroSeconds = max(0, d.integer(forKey: "arcane.mod.skip_intro_seconds"))
        skipOutroSeconds = max(0, d.integer(forKey: "arcane.mod.skip_outro_seconds"))
        aspectMode = d.string(forKey: "arcane.mod.aspect_mode") ?? AspectMode.fit.rawValue
        let sc = d.integer(forKey: "arcane.mod.search_concurrency")
        searchConcurrency = sc >= 2 ? min(12, sc) : 8
    }

    private func save(_ key: String, _ value: Any) {
        UserDefaults.standard.set(value, forKey: "arcane.mod." + key)
    }
}
