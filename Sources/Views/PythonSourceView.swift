import SwiftUI
import UniformTypeIdentifiers

/// Python 源批量/目录导入（对应 `PythonBatch` / `PyDirImport`）。
struct PythonSourceView: View {
    @State private var sources: [PythonSourceItem] = []
    @State private var showImporter = false
    @State private var message: String?

    var body: some View {
        List {
            if sources.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.badge.gearshape").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("还没有导入 Python 源").font(.headline)
                    Text("选择多个 .py 文件批量导入；iOS 端运行 py 源需要 Python 运行时（M3 后续）。")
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
                    }
                    Text(item.fileName).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .onDelete { sources.remove(atOffsets: $0) }
            if let m = message { Text(m).font(.caption).foregroundStyle(.secondary) }
        }
        .navigationTitle("Python 源导入")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) { Button("导入") { showImporter = true } }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [UTType(filenameExtension: "py") ?? .sourceCode], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            var items: [(String, String)] = []
            for url in urls {
                guard url.startAccessingSecurityScopedResource() else { continue }
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    items.append((url.lastPathComponent, text))
                }
                url.stopAccessingSecurityScopedResource()
            }
            let parsed = PythonSourceTools.filter(items)
            sources = parsed
            message = "已导入 \(parsed.count) 个 Python 源（运行需 Python 运行时）"
        }
    }
}
