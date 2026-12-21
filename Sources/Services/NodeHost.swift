import Foundation
import Combine

/// nodejs-mobile（Node 18.20.4）宿主封装：对应原包的 libnode.so + assets/node/payload.json。
///
/// 原版 mac-host.js 的启动契约：`node host.js <packageDir>`，packageDir 需要包含
/// `index.js`、`index.config.js`（CatPaw 引擎包）。
/// 内嵌模式下（mac-host.js 1265 行起）通过环境变量 `CATPAW_DART_MSG_PORT` 指向的本地 `/msg`
/// 服务上报端口：`{"action":"catpawPort","port":...}`；`tvbox_js/host.js` 上报 `catpawJsPort` + token。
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
    @Published private(set) var enginePort: Int = 0
    @Published private(set) var jsHostPort: Int = 0
    @Published private(set) var jsHostToken: String = ""

    let bridge = JSBridge()
    private let msgServer = JSMessageServer()
    private var started = false

    private init() {
        msgServer.onMessage = { [weak self] msg in
            self?.handleMessage(msg)
        }
    }

    /// 引擎包目录（可写，位于 Application Support 下）。
    var engineDirectoryURL: URL? {
        guard !projectDirectory.isEmpty else { return nil }
        return URL(fileURLWithPath: projectDirectory).appendingPathComponent("engine", isDirectory: true)
    }

    private func handleMessage(_ msg: JSMessageServer.Message) {
        switch msg.action {
        case "catpawPort":
            if let p = msg.port { enginePort = p }
        case "catpawJsPort":
            if let p = msg.port {
                jsHostPort = p
                jsHostToken = msg.token ?? ""
                bridge.attach(port: p, token: msg.token ?? "")
            }
        default:
            break
        }
    }

    /// 选取可写根目录：优先 Application Support/nodejs-project，若不存在则从 bundle 复制一份。
    /// 同时补齐内置 JS 引擎引导包（engine/index.js + index.config.js）：旧版本安装留下的
    /// Application Support 目录里没有 engine，升级后也要能自动补上，无需用户手动放文件。
    private func prepareProjectDirectory() throws -> URL {
        let fm = FileManager.default
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dest = support.appendingPathComponent("nodejs-project", isDirectory: true)
        let bundled = Bundle.main.url(forResource: "nodejs-project", withExtension: nil)
        if !fm.fileExists(atPath: dest.appendingPathComponent("main.js").path) {
            guard let src = bundled else {
                throw NSError(domain: "ArcaneIOS.NodeHost", code: 1, userInfo: [NSLocalizedDescriptionKey: "bundle 内缺少 nodejs-project 资源"])
            }
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: src, to: dest)
        }
        let engineDir = dest.appendingPathComponent("engine", isDirectory: true)
        let engineEntry = engineDir.appendingPathComponent("index.js")
        if !fm.fileExists(atPath: engineEntry.path),
           let bundledEngine = bundled?.appendingPathComponent("engine", isDirectory: true),
           fm.fileExists(atPath: bundledEngine.appendingPathComponent("index.js").path) {
            try? fm.createDirectory(at: engineDir, withIntermediateDirectories: true)
            for name in ["index.js", "index.config.js"] {
                let src = bundledEngine.appendingPathComponent(name)
                let dst = engineDir.appendingPathComponent(name)
                guard fm.fileExists(atPath: src.path) else { continue }
                try? fm.removeItem(at: dst)
                try? fm.copyItem(at: src, to: dst)
            }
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

            // 先起 /msg 本地服务并告知 Node，宿主才会通过它上报端口（内嵌模式不依赖 stdout）
            if let msgPort = try? msgServer.start() {
                setenv("CATPAW_DART_MSG_PORT", String(msgPort), 1)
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
