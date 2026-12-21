import Foundation

/// Python 源导入条目（对应 `PythonBatch` / `PyDirImport`）。
struct PythonSourceItem: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let fileName: String
    let content: String
}

/// Python 源导入纯逻辑（不依赖文件系统，可单测）。
enum PythonSourceTools {
    /// 是否 Python 源文件（.py）。
    static func isPythonFile(_ name: String) -> Bool {
        (name as NSString).pathExtension.lowercased() == "py"
    }

    /// 从文件名推导源名称（去掉 .py 与常见前缀）。
    static func sourceName(from fileName: String) -> String {
        var base = (fileName as NSString).deletingPathExtension
        for prefix in ["csp_", "py_", "spider_"] {
            if base.lowercased().hasPrefix(prefix) { base = String(base.dropFirst(prefix.count)); break }
        }
        return base.isEmpty ? fileName : base
    }

    /// 批量过滤：只保留 .py 文件，按源名称去重（保留首个）。
    static func filter(_ items: [(fileName: String, content: String)]) -> [PythonSourceItem] {
        var seen = Set<String>()
        var out: [PythonSourceItem] = []
        for item in items {
            guard isPythonFile(item.fileName) else { continue }
            let name = sourceName(from: item.fileName)
            guard seen.insert(name).inserted else { continue }
            out.append(PythonSourceItem(name: name, fileName: item.fileName, content: item.content))
        }
        return out
    }

    /// 粗略校验 Python 源内容是否含 spider 入口（不同框架入口不同，这里做宽泛匹配）。
    static func looksValid(_ content: String) -> Bool {
        let lower = content.lowercased()
        return lower.contains("def ") || lower.contains("class ") || lower.contains("import ")
    }
}
