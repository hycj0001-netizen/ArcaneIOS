import Foundation
import Combine

/// nodejs-mobile（Node 18.20.4）宿主封装：对应原包的 libnode.so + assets/node/payload.json。
///
/// 原版 mac-host.js 的启动契约：`node host.js <packageDir>`，packageDir 需要包含
/// `index.js`、`index.config.js`（CatPaw 引擎包）。M3 阶段先搭好启动链路，
/// 引擎包由用户/订阅提供到可写目录后即可拉起。
@MainActor
final class NodeHost: ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case running
        case failed(String)
    }

    static let shared = NodeHost()

    @Published private(set) var state: State = .idle
    @Published private(set) var projectDirectory: String = ""

    private var started = false

    private init() {}

    /// 引擎包目录（可写，位于 Application Support 下）。
    var engineDirectoryURL: URL? {
        guard !projectDirectory.isEmpty else { return nil }
        return URL(fileURLWithPath: projectDirectory).appendingPathComponent("engine", isDirectory: true)
    }

    /// 选取可写根目录：优先 Application Support/nodejs-project，若不存在则从 bundle 复制一份。
    private func prepareProjectDirectory() throws -> URL {
        let fm = FileManager.default
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dest = support.appendingPathComponent("nodejs-project", isDirectory: true)
        if !fm.fileExists(atPath: dest.appendingPathComponent("main.js").path) {
            guard let src = Bundle.main.url(forResource: "nodejs-project", withExtension: nil) else {
                throw NSError(domain: "ArcaneIOS.NodeHost", code: 1, userInfo: [NSLocalizedDescriptionKey: "bundle 内缺少 nodejs-project 资源"])
            }
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: src, to: dest)
        }
        return dest
    }

    /// 启动 Node 运行时（整个进程生命周期内只允许启动一次）。
    func startIfNeeded() {
        guard !started else { return }
        started = true
        state = .starting
        do {
            let projectDir = try prepareProjectDirectory()
            projectDirectory = projectDir.path

            let fm = FileManager.default
            let cacheDir = try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("js_cache", isDirectory: true)
            try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            setenv("CATPAW_JS_CACHE_DIR", cacheDir.path, 1)

            let engineDir = projectDir.appendingPathComponent("engine", isDirectory: true)
            try fm.createDirectory(at: engineDir, withIntermediateDirectories: true)
            let engineEntry = engineDir.appendingPathComponent("index.js")
            guard fm.fileExists(atPath: engineEntry.path) else {
                state = .failed("尚未安装 JS 引擎包（需要把含 index.js / index.config.js 的引擎包放到 Application Support/nodejs-project/engine/）")
                return
            }

            let args = ["node", projectDir.appendingPathComponent("main.js").path, engineDir.path]
            let thread = Thread {
                NodeRunner.startEngine(withArguments: args)
            }
            thread.name = "arcane-node"
            thread.stackSize = 4 * 1024 * 1024
            thread.start()
            state = .running
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
