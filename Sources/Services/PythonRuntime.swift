import Foundation

enum PythonRuntimeError: LocalizedError {
    case unavailable
    case startFailed(String)
    case callFailed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "App 包内缺少 python.bundle 运行时"
        case .startFailed(let message): return "Python 运行时启动失败：\(message)"
        case .callFailed(let message): return message
        }
    }
}

/// 嵌入式 CPython 3.13 运行时（底座来自 BieCuiLe iOS 的 serious_python 资产：
/// Python.framework + python.bundle（stdlib / site-packages / app）+ 106 个扩展模块 framework）。
/// - 解释器只在首次使用 Python 源时初始化；
/// - 所有调用在专用串行队列执行，GIL 由 ArcanePythonRuntime 加锁/释放。
final class PythonRuntime {
    static let shared = PythonRuntime()
    private let queue = DispatchQueue(label: "arcane.python", qos: .userInitiated)
    private let lock = NSLock()
    private var startResult: Result<String, PythonRuntimeError>?

    static var bundleURL: URL? {
        Bundle.main.url(forResource: "python.bundle", withExtension: nil)
    }

    var isBundled: Bool { Self.bundleURL != nil }

    /// 首次启动解释器：主线程执行 Py_Initialize（避免后台首初始化与 UI 启动竞争），
    /// 之后的 Python 调用走专用串行队列并各自持有 GIL。
    @discardableResult
    func startIfNeeded() -> Result<String, PythonRuntimeError> {
        if !Thread.isMainThread {
            return DispatchQueue.main.sync { self.startIfNeeded() }
        }
        lock.lock()
        defer { lock.unlock() }
        if let existing = startResult { return existing }
        guard let url = Self.bundleURL else {
            let failure: Result<String, PythonRuntimeError> = .failure(.unavailable)
            startResult = failure
            return failure
        }
        var errorText: NSString?
        let version = ArcanePythonRuntime.start(withResourcePath: url.path, error: &errorText)
        let result: Result<String, PythonRuntimeError>
        if let version = version {
            result = .success(version)
        } else {
            result = .failure(.startFailed((errorText as String?) ?? "未知错误"))
        }
        startResult = result
        return result
    }

    /// 调用 app/arcane_bridge.py 的 call(key, path, ext, method, argsJSON)，返回 JSON 字符串。
    func call(key: String, path: String, ext: String, method: String, argsJSON: String) async throws -> String {
        switch startIfNeeded() {
        case .failure(let error): throw error
        case .success: break
        }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                var errorText: NSString?
                let out = ArcanePythonRuntime.call(withKey: key, path: path, ext: ext, method: method, argsJSON: argsJSON, error: &errorText)
                if let out = out {
                    continuation.resume(returning: out)
                } else {
                    continuation.resume(throwing: PythonRuntimeError.callFailed((errorText as String?) ?? "Python 调用失败"))
                }
            }
        }
    }
}
