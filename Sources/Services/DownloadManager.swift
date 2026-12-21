import Foundation
import Combine
import UserNotifications

/// 下载中心（对应 `DownloadCenter`）：基于 URLSessionDownloadTask 的队列下载，带断点续传数据持久化。
@MainActor
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var tasks: [DownloadTaskItem] = []
    @Published private(set) var wifiOnly: Bool = false
    /// 是否已获得本地通知权限（下载完成通知）。
    @Published private(set) var notificationsAuthorized: Bool = false

    private var backgroundTasks: [UUID: URLSessionDownloadTask] = [:]
    private var resumeData: [UUID: Data] = [:]
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForResource = 3600
        cfg.allowsCellularAccess = true
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    private let storageKey = "arcane.downloads.v1"
    private let wifiKey = "arcane.downloads.wifiOnly.v1"

    private override init() {
        super.init()
        load()
    }

    // MARK: - 持久化

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([DownloadTaskItem].self, from: data) {
            tasks = saved
        }
        wifiOnly = UserDefaults.standard.bool(forKey: wifiKey)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    func setWifiOnly(_ value: Bool) {
        wifiOnly = value
        UserDefaults.standard.set(value, forKey: wifiKey)
    }

    // MARK: - 目录

    /// 下载目录（Documents/Downloads）。
    var downloadsDirectory: URL {
        let fm = FileManager.default
        let docs = (try? fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) { try? fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        return dir
    }

    func fileURL(for item: DownloadTaskItem) -> URL {
        downloadsDirectory.appendingPathComponent(item.fileName)
    }

    // MARK: - 任务操作

    /// 请求本地通知权限（用于「下载完成」通知）。
    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            Task { @MainActor in self?.notificationsAuthorized = granted }
        }
    }

    private func notifyCompletion(_ item: DownloadTaskItem) {
        let content = UNMutableNotificationContent()
        content.title = "下载完成"
        content.body = "\(item.videoName) \(item.episodeName)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: "download-\(item.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func enqueue(video: CmsVideo, episode: CmsEpisode) {
        let raw = episode.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
        guard let url = URL(string: normalized) else { return }
        if tasks.contains(where: { $0.url == normalized && $0.status != .failed }) { return }
        requestNotificationPermission()
        let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension
        let safeName = (video.name + "_" + episode.name).replacingOccurrences(of: "/", with: "_")
        let item = DownloadTaskItem(
            id: UUID(), videoName: video.name, episodeName: episode.name, url: normalized,
            fileName: "\(safeName).\(ext)", status: .waiting, totalBytes: 0, downloadedBytes: 0,
            errorText: nil, createdAt: Date()
        )
        tasks.insert(item, at: 0)
        save()
        start(id: item.id)
    }

    func start(id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }), let url = URL(string: tasks[idx].url) else { return }
        tasks[idx].status = .downloading
        tasks[idx].errorText = nil
        save()
        var req = URLRequest(url: url)
        req.setValue(CmsClient.userAgent, forHTTPHeaderField: "User-Agent")
        let task: URLSessionDownloadTask
        if let data = resumeData[id] {
            task = session.downloadTask(withResumeData: data)
            resumeData.removeValue(forKey: id)
        } else {
            task = session.downloadTask(with: req)
        }
        backgroundTasks[id] = task
        task.resume()
    }

    func pause(id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        if let task = backgroundTasks[id] {
            task.cancel { [weak self] data in
                Task { @MainActor in
                    if let data = data { self?.resumeData[id] = data }
                }
            }
            backgroundTasks.removeValue(forKey: id)
        }
        tasks[idx].status = .paused
        save()
    }

    func remove(id: UUID) {
        pause(id: id)
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        let item = tasks[idx]
        try? FileManager.default.removeItem(at: fileURL(for: item))
        tasks.remove(at: idx)
        resumeData.removeValue(forKey: id)
        save()
    }

    func removeCompleted() {
        for item in tasks where item.status == .completed {
            try? FileManager.default.removeItem(at: fileURL(for: item))
        }
        tasks.removeAll { $0.status == .completed }
        save()
    }

    func clearAll() {
        for item in tasks { try? FileManager.default.removeItem(at: fileURL(for: item)) }
        tasks = []
        resumeData = [:]
        save()
    }

    /// 本地文件路径（已完成任务），用于内置播放。
    func localURL(for item: DownloadTaskItem) -> URL? {
        let url = fileURL(for: item)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - 内部更新

    fileprivate func update(id: UUID, _ body: (inout DownloadTaskItem) -> Void) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        body(&tasks[idx])
        save()
    }
}

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let idString = downloadTask.originalRequest?.url?.absoluteString ?? ""
        Task { @MainActor in
            guard let idx = tasks.firstIndex(where: { $0.url == idString }) else { return }
            let dest = fileURL(for: tasks[idx])
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: location, to: dest)
                let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? tasks[idx].downloadedBytes
                tasks[idx].downloadedBytes = size
                tasks[idx].totalBytes = max(tasks[idx].totalBytes, size)
                tasks[idx].status = .completed
                backgroundTasks.removeValue(forKey: tasks[idx].id)
                notifyCompletion(tasks[idx])
            } catch {
                tasks[idx].status = .failed
                tasks[idx].errorText = error.localizedDescription
            }
            save()
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let idString = downloadTask.originalRequest?.url?.absoluteString ?? ""
        Task { @MainActor in
            guard let idx = tasks.firstIndex(where: { $0.url == idString }) else { return }
            tasks[idx].downloadedBytes = totalBytesWritten
            if totalBytesExpectedToWrite > 0 { tasks[idx].totalBytes = totalBytesExpectedToWrite }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error else { return }
        let idString = task.originalRequest?.url?.absoluteString ?? ""
        let ns = error as NSError
        Task { @MainActor in
            guard let idx = tasks.firstIndex(where: { $0.url == idString }) else { return }
            if let data = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                resumeData[tasks[idx].id] = data
                tasks[idx].status = .paused
            } else if tasks[idx].status == .downloading {
                tasks[idx].status = .failed
                tasks[idx].errorText = error.localizedDescription
            }
            backgroundTasks.removeValue(forKey: tasks[idx].id)
            save()
        }
    }
}
