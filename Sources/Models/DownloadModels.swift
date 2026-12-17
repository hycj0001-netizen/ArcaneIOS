import Foundation

/// 下载任务（对应 `DownloadCenter` 的下载中心条目）。
struct DownloadTaskItem: Codable, Identifiable, Hashable {
    enum Status: String, Codable {
        case waiting
        case downloading
        case paused
        case completed
        case failed
    }

    let id: UUID
    let videoName: String
    let episodeName: String
    let url: String
    let fileName: String
    var status: Status
    var totalBytes: Int64
    var downloadedBytes: Int64
    var errorText: String?
    let createdAt: Date

    var progress: Double {
        Self.progress(downloaded: downloadedBytes, total: totalBytes)
    }

    /// 纯逻辑：进度计算（0~1，未知总大小时为 0）。
    static func progress(downloaded: Int64, total: Int64) -> Double {
        guard total > 0, downloaded > 0 else { return 0 }
        return min(1.0, Double(downloaded) / Double(total))
    }

    var progressText: String {
        let f = ByteCountFormatter.string(fromByteCount: downloadedBytes, countStyle: .file)
        if totalBytes > 0 {
            let t = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
            return "\(f) / \(t)"
        }
        return f
    }
}
