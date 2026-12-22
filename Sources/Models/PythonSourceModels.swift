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

    /// 站点 api → 本地源文件名：去掉查询串/锚点并取最后一段，如 `csp_DoubanSearch` → `csp_DoubanSearch.py`、
    /// `https://host/x/foo.py?v=1` → `foo.py`。
    static func localFileName(forAPI api: String) -> String? {
        var s = api.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if let idx = s.firstIndex(where: { $0 == "?" || $0 == "#" }) { s = String(s[..<idx]) }
        if let url = URL(string: s), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            s = url.lastPathComponent
        } else {
            s = (s as NSString).lastPathComponent
        }
        guard !s.isEmpty else { return nil }
        return s.lowercased().hasSuffix(".py") ? s : s + ".py"
    }

    /// 站点 api 可能对应的本地 .py 文件名候选（目前就是按 api 推导出的文件名）。
    /// csp_DoubanSearch 这类 Android JAR 类名，只要用户导入同名 `csp_DoubanSearch.py` 就能走 Python 运行时。
    static func candidateFileNames(forAPI api: String) -> [String] {
        if let name = localFileName(forAPI: api) { return [name] }
        return []
    }

    /// 解码 .py 文件字节：先按 UTF-8，失败再尝试 GB18030（中文 Python 源常见），最后 ISO-8859-1。
    /// 返回 nil 表示无法作为文本读取（空文件返回空串）。
    static func decodeText(_ data: Data) -> String? {
        if data.isEmpty { return "" }
        if let s = String(data: data, encoding: .utf8) { return s }
        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let s = String(data: data, encoding: String.Encoding(rawValue: gb18030)) { return s }
        if let s = String(data: data, encoding: .isoLatin1) { return s }
        #endif
        return nil
    }
}

/// Python 源本地存储（批量导入后落盘到 Application Support/ArcanePythonSources/，重启后仍在）。
enum PythonSourceStore {
    static let directoryName = "ArcanePythonSources"

    static func directoryURL() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent(directoryName, isDirectory: true)
    }

    /// 读取已保存的全部 .py 源（按文件名排序）。
    static func load() -> [PythonSourceItem] {
        guard let dir = directoryURL() else { return [] }
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { PythonSourceTools.isPythonFile($0.lastPathComponent) }
            .compactMap { url -> PythonSourceItem? in
                guard let data = try? Data(contentsOf: url), let text = PythonSourceTools.decodeText(data) else { return nil }
                return PythonSourceItem(name: PythonSourceTools.sourceName(from: url.lastPathComponent), fileName: url.lastPathComponent, content: text)
            }
            .sorted { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
    }

    /// 写入一组源文件（同名覆盖），返回成功写入的数量。
    @discardableResult
    static func save(_ items: [(fileName: String, content: String)]) -> Int {
        guard let dir = directoryURL() else { return 0 }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return 0
        }
        var saved = 0
        for item in items {
            let safeName = (item.fileName as NSString).lastPathComponent
            guard PythonSourceTools.isPythonFile(safeName), !safeName.isEmpty, let data = item.content.data(using: .utf8) else { continue }
            let url = dir.appendingPathComponent(safeName)
            if (try? data.write(to: url, options: .atomic)) != nil { saved += 1 }
        }
        return saved
    }

    static func delete(fileName: String) {
        guard let dir = directoryURL() else { return }
        let safeName = (fileName as NSString).lastPathComponent
        guard PythonSourceTools.isPythonFile(safeName) else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(safeName))
    }

    static func removeAll() {
        guard let dir = directoryURL() else { return }
        try? FileManager.default.removeItem(at: dir)
    }
}
