import SwiftUI
import UniformTypeIdentifiers

/// Python 源批量/目录导入（对应 `PythonBatch` / `PyDirImport`）。
/// 选中的 .py 文件读取后保存到 Application Support/ArcanePythonSources/，重启页面后仍在。
struct PythonSourceView: View {
    @State private var sources: [PythonSourceItem] = []
    @State private var showImporter = false
    @State private var message: String?
    @State private var loading = false

    var body: some View {
        List {
            if sources.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.badge.gearshape").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("还没有导入 Python 源").font(.headline)
                    Text("选择多个 .py 文件批量导入，导入后会保存在本机并由内置 Python 3.13 运行：api 为 http(s)://…py 的站点自动使用；csp_ 类名的站点需要同名 .py（例如 csp_DoubanSearch.py）。")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                    Button("选择 .py 文件") { showImporter = true }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(sources) { item in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(item.name).font(.subheadline)
                        if PythonSourceTools.looksValid(item.content) {
                            Text("有效").font(.caption2).foregroundStyle(.green)
                        } else {
                            Text("内容可疑").font(.caption2).foregroundStyle(.orange)
                        }
                        Spacer()
                        Text("\(item.content.count) 字符").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(item.fileName).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                let removed = offsets.map { sources[$0] }
                for item in removed { PythonSourceStore.delete(fileName: item.fileName) }
                sources.remove(atOffsets: offsets)
                message = removed.isEmpty ? nil : "已删除 \(removed.count) 个 Python 源"
            }
            if let m = message {
                Text(m).font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Python 源导入")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("导入") { showImporter = true }
            }
            if !sources.isEmpty {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("清空", role: .destructive) {
                        PythonSourceStore.removeAll()
                        sources = []
                        message = "已清空本机保存的 Python 源"
                    }
                }
            }
        }
        .task {
            if sources.isEmpty {
                loading = true
                sources = PythonSourceStore.load()
                loading = false
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [UTType.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                handlePickedFiles(urls)
            case .failure(let error):
                message = "选择文件失败：\(error.localizedDescription)"
            }
        }
    }

    /// 读取用户选中的文件：
    /// - 不把 startAccessingSecurityScopedResource() 的返回值当成硬门槛（部分文件返回 false 仍可读）；
    /// - 允许任意文件类型，选中后再按 .py 过滤，避免 iOS 对 .py 的 UTI 识别不一致导致回调里拿不到文件；
    /// - 读取失败 / 非 .py 都给出明确提示，不让界面看起来「没反应」。
    private func handlePickedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else {
            message = "没有选中文件"
            return
        }
        var items: [(fileName: String, content: String)] = []
        var skipped = 0
        var failed: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let fileName = url.lastPathComponent
            guard PythonSourceTools.isPythonFile(fileName) else {
                skipped += 1
                continue
            }
            if let data = try? Data(contentsOf: url), let text = PythonSourceTools.decodeText(data) {
                items.append((fileName: fileName, content: text))
            } else {
                failed.append(fileName)
            }
        }
        let parsed = PythonSourceTools.filter(items)
        guard !parsed.isEmpty else {
            var reasons: [String] = []
            if skipped > 0 { reasons.append("忽略了 \(skipped) 个非 .py 文件") }
            if !failed.isEmpty { reasons.append("读取失败：\(failed.joined(separator: "、"))") }
            message = reasons.isEmpty ? "没有可导入的 .py 文件" : reasons.joined(separator: "；")
            return
        }
        let saved = PythonSourceStore.save(parsed.map { (fileName: $0.fileName, content: $0.content) })
        sources = PythonSourceStore.load()
        var summary = "已导入 \(parsed.count) 个 Python 源（\(saved) 个已保存到本机）"
        if skipped > 0 { summary += "，忽略 \(skipped) 个非 .py 文件" }
        if !failed.isEmpty { summary += "，读取失败：\(failed.joined(separator: "、"))" }
        summary += "。已保存，api 为 .py 的站点与同名 csp_ 站点会直接使用内置 Python 3.13 运行。"
        message = summary
    }
}
