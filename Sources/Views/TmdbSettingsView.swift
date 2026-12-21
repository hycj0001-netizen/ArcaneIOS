import SwiftUI

/// TMDB 配置页（对应 `TmdbCover` 的 TMDB 设置）。
struct TmdbSettingsView: View {
    @State private var config: TmdbConfig = TmdbStore.load()
    @State private var saved = false
    @AppStorage(PosterPoolStore.modeKey) private var posterModeRaw = PosterDisplayMode.fixed.rawValue

    var body: some View {
        Form {
            Section("详情页海报展示") {
                Picker("海报展示", selection: $posterModeRaw) {
                    ForEach(PosterDisplayMode.allCases) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                Text("固定：始终第一张；随机：每次进入随机一张；轮播：海报池每 8 秒轮播一张（最多 20 张，无字优先、有字补齐）。匹配 TMDB 后会自动拉取海报池。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("TMDB 配置") {
                SecureField("API Key（Bearer Token 或 v3 key）", text: $config.apiKey)
                TextField("图片基础地址", text: $config.imageBase)
                    .font(.caption)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Picker("封面尺寸", selection: $config.posterSize) {
                    ForEach(TmdbConfig.posterSizes, id: \.self) { s in
                        Text(s).tag(s)
                    }
                }
            }
            Section {
                Button("保存") {
                    TmdbStore.save(config)
                    saved = true
                }
                .disabled(!TmdbTools.isValid(config))
                Button("恢复默认图片地址") {
                    config.imageBase = TmdbConfig.defaultImageBase
                }
                if let url = TmdbTools.posterURL(path: "/example.jpg", config: config) {
                    Text("封面 URL 示例：\(url.absoluteString)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } footer: {
                Text("配置 TMDB 后可用于匹配影片元数据与封面。API Key 仅保存在本机。")
            }
            if saved {
                Section {
                    Text("已保存").font(.caption).foregroundStyle(.green)
                }
            }
        }
        .navigationTitle("TMDB 设置")
    }
}
