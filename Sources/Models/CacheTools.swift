import Foundation

/// 缓存大小计算与格式化（对应 `LibraryScreensKt` 的「缓存管理 / 图片与临时缓存」）。
enum CacheTools {
    /// 递归统计目录占用字节数（目录不存在返回 0）。
    static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true, let size = values?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    /// 字节数格式化为可读文本（B / KB / MB / GB）。
    static func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1 { return "\(bytes) B" }
        let mb = kb / 1024.0
        if mb < 1 { return String(format: "%.1f KB", kb) }
        let gb = mb / 1024.0
        if gb < 1 { return String(format: "%.2f MB", mb) }
        return String(format: "%.2f GB", gb)
    }
}
