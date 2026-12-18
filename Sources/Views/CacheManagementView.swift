import SwiftUI

/// 缓存管理（对应 `LibraryScreensKt` 的「缓存管理 / 图片与临时缓存 / 清除」）。
struct CacheManagementView: View {
    @State private var imageCacheBytes: Int64 = 0
    @State private var jsCacheBytes: Int64 = 0
    @State private var message: String?

    var body: some View {
        List {
            Section("图片与临时缓存") {
                LabeledContent("图片缓存（URLCache）", value: CacheTools.formatBytes(imageCacheBytes))
                LabeledContent("JS 运行时缓存", value: CacheTools.formatBytes(jsCacheBytes))
                Button("清除图片缓存") {
                    URLCache.shared.removeAllCachedResponses()
                    refresh()
                    message = "已清除图片缓存"
                }
                Button("清除 JS 运行时缓存", role: .destructive) {
                    clearJSCache()
                    refresh()
                    message = "已清除 JS 运行时缓存"
                }
            }
            if let m = message {
                Section {
                    Text(m).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Text("图片缓存由系统 URLCache 管理，用于海报/封面加载加速；JS 运行时缓存为爬虫引擎运行期生成的临时文件。清除不影响订阅、观看历史与收藏。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("缓存管理")
        .onAppear { refresh() }
    }

    private func jsCacheURL() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("js_cache", isDirectory: true)
    }

    private func refresh() {
        imageCacheBytes = Int64(URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage)
        if let url = jsCacheURL() {
            jsCacheBytes = CacheTools.directorySize(url)
        }
    }

    private func clearJSCache() {
        guard let url = jsCacheURL() else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
