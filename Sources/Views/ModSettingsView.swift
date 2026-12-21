import SwiftUI

/// mod 层偏好设置页（对应 `ModPrefs` + `LibraryScreensKt` 的「界面和功能」「播放设置」）。
struct ModSettingsView: View {
    @EnvironmentObject private var modPrefs: ModPrefs
    @AppStorage(DanmakuSettings.opacityKey) private var danmakuOpacity: Double = 0.9
    @AppStorage(DanmakuSettings.speedKey) private var danmakuWindow: Double = 8.0
    @AppStorage(DanmakuSettings.scaleKey) private var danmakuScale: Double = 1.0
    @AppStorage(DanmakuSettings.apiTemplateKey) private var danmakuTemplate: String = ""
    @AppStorage("arcane.customAppName.v1") private var customAppName: String = ""
    @AppStorage(SubtitleSettings.sizeKey) private var subtitleSize: Double = 18
    @AppStorage(SubtitleSettings.bottomKey) private var subtitleBottom: Double = 60
    @State private var subtitleStyle: SubtitleStyle = SubtitleStyleStore.load()
    @AppStorage(AnimationPrefs.animKey) private var animStyleRaw = PlaybackAnimStyle.fade.rawValue
    @AppStorage(AnimationPrefs.navKey) private var navFadeRaw = NavFadeMode.standard.rawValue
    @AppStorage(AnimationPrefs.exitKey) private var smoothExit = false

    var body: some View {
        List {
            Section("弹幕显示（播放页菜单加载弹幕后生效）") {
                HStack {
                    Text("不透明度")
                    Slider(value: $danmakuOpacity, in: 0.2...1.0)
                    Text("\(Int(danmakuOpacity * 100))%").font(.caption).foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                }
                HStack {
                    Text("滚动时长")
                    Slider(value: $danmakuWindow, in: 4...14, step: 1)
                    Text("\(Int(danmakuWindow)) 秒").font(.caption).foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                }
                HStack {
                    Text("字号缩放")
                    Slider(value: $danmakuScale, in: 0.6...1.6, step: 0.1)
                    Text(String(format: "%.1fx", danmakuScale)).font(.caption).foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                }
                TextField("弹幕 API 模板，如 https://host/api?name={name}&episode={episode}", text: $danmakuTemplate)
                    .font(.caption)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Text("占位符：{name} 片名（自动 URL 编码）、{episode} 集号；接口需返回 B 站 XML 或 JSON 弹幕数组。播放页菜单「从弹幕 API 加载」使用。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("应用") {
                TextField("应用名称（留空为 Arcane）", text: $customAppName)
                Text("对应 mod 的 custom_app_name：自定义 App 内的显示名称（图标名称由系统限制不可运行时修改）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("界面") {
                Picker("主题", selection: $modPrefs.globalTheme) {
                    ForEach(ArcaneTheme.allCases) { t in
                        Text(t.displayName).tag(t.rawValue)
                    }
                }
                NavigationLink {
                    BadgeSettingsView()
                } label: {
                    LabeledContent("媒体徽章", value: "\(BadgeStore.load().count) 个")
                }
                NavigationLink {
                    BadgePackSettingsView()
                } label: {
                    LabeledContent("线路徽章包", value: "\(BadgePackCatalog.descriptor(for: BadgePackStore.activePackID)?.name ?? "Gold") · \(Int((BadgePackStore.badgeSizeScale * 100).rounded()))%")
                }
                Picker("选集列表样式", selection: $modPrefs.episodeListMode) {
                    Text("网格").tag("grid")
                    Text("列表").tag("list")
                }
                HStack {
                    Text("首页轮播高度")
                    Slider(value: $modPrefs.homeHeroHeightPercent, in: 25...65, step: 1)
                    Text("\(Int(modPrefs.homeHeroHeightPercent))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }
            Section("播放") {
                Toggle("进入详情页自动播放", isOn: $modPrefs.detailAutoPlay)
                Toggle("详情页下滑小窗播放", isOn: $modPrefs.detailPullPlay)
                Toggle("长按画面 2 倍速", isOn: $modPrefs.longPressSpeed)
                Toggle("预加载", isOn: $modPrefs.preloadEnabled)
                HStack {
                    Text("外挂字幕字号")
                    Slider(value: $subtitleSize, in: 10...32, step: 1)
                    Text("\(Int(subtitleSize))").font(.caption).foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
                }
                HStack {
                    Text("字幕距底部")
                    Slider(value: $subtitleBottom, in: 20...160, step: 5)
                    Text("\(Int(subtitleBottom))").font(.caption).foregroundStyle(.secondary).frame(width: 32, alignment: .trailing)
                }
                HStack {
                    Text("字幕颜色")
                    TextField("FFFFFF", text: Binding(
                        get: { subtitleStyle.textColorHex },
                        set: { subtitleStyle.textColorHex = $0; SubtitleStyleStore.save(subtitleStyle) }
                    ))
                    .font(.caption)
                    .frame(width: 90)
                    Text("背景色")
                    TextField("000000", text: Binding(
                        get: { subtitleStyle.backgroundColorHex },
                        set: { subtitleStyle.backgroundColorHex = $0; SubtitleStyleStore.save(subtitleStyle) }
                    ))
                    .font(.caption)
                    .frame(width: 90)
                }
                HStack {
                    Text("背景不透明度")
                    Slider(value: Binding(
                        get: { subtitleStyle.backgroundOpacity },
                        set: { subtitleStyle.backgroundOpacity = $0; SubtitleStyleStore.save(subtitleStyle) }
                    ), in: 0...1)
                    Text("\(Int(subtitleStyle.backgroundOpacity * 100))%").font(.caption).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                }
                Toggle("字幕粗体", isOn: Binding(
                    get: { subtitleStyle.bold },
                    set: { subtitleStyle.bold = $0; SubtitleStyleStore.save(subtitleStyle) }
                ))
                Toggle("播完自动下一集", isOn: $modPrefs.autoNextEpisode)
                Stepper("跳过片头：\(modPrefs.skipIntroSeconds) 秒", value: $modPrefs.skipIntroSeconds, in: 0...600, step: 5)
                Stepper("跳过片尾：\(modPrefs.skipOutroSeconds) 秒", value: $modPrefs.skipOutroSeconds, in: 0...600, step: 5)
                Picker("画面比例", selection: $modPrefs.aspectMode) {
                    ForEach(AspectMode.allCases) { m in
                        Text(m.displayName).tag(m.rawValue)
                    }
                }
                Picker("播放进出场动画", selection: $animStyleRaw) {
                    ForEach(PlaybackAnimStyle.allCases) { s in
                        Text(s.displayName).tag(s.rawValue)
                    }
                }
                Picker("导航淡入淡出", selection: $navFadeRaw) {
                    ForEach(NavFadeMode.allCases) { m in
                        Text(m.displayName).tag(m.rawValue)
                    }
                }
                Toggle("平滑退出", isOn: $smoothExit)
            }
            Section("搜索") {
                Toggle("默认精确搜索", isOn: $modPrefs.exactSearch)
                Stepper("并发站源数：\(modPrefs.searchConcurrency)", value: $modPrefs.searchConcurrency, in: 2...12)
            }
            Section("历史") {
                Picker("观看历史上限", selection: $modPrefs.historyLimit) {
                    Text("50 条").tag(50)
                    Text("100 条").tag(100)
                    Text("200 条").tag(200)
                }
            }
        }
        .navigationTitle("界面与功能")
    }
}
