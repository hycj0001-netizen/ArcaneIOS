import SwiftUI

/// WebDAV/局域网（对应 `WebDavStatusSection`）：连接配置与状态检测。
struct WebDavView: View {
    @State private var config: WebDavConfig = WebDavStore.load()
    @State private var status: String = ""
    @State private var checking = false
    @State private var saved = false

    var body: some View {
        Form {
            Section("WebDAV 连接") {
                TextField("服务器地址（http/https）", text: $config.server)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("用户名（可选）", text: $config.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("密码（可选）", text: $config.password)
                TextField("远程路径（默认 /）", text: $config.remotePath)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                Button("保存配置") {
                    config.remotePath = WebDavTools.normalizePath(config.remotePath)
                    WebDavStore.save(config)
                    saved = true
                }
                .disabled(!WebDavTools.validServer(config.server))
                Button(checking ? "检测中…" : "测试连接") { Task { await checkConnection() } }
                    .disabled(!WebDavTools.validServer(config.server) || checking)
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                if saved { Text("已保存").font(.caption).foregroundStyle(.green) }
            } footer: {
                Text("当前版本提供连接配置与状态检测；通过 WebDAV 浏览/播放远程文件需系统文件 App 或后续版本接入。")
            }
        }
        .navigationTitle("WebDAV / 局域网")
        .onAppear { status = WebDavTools.status(config: config) }
    }

    private func checkConnection() async {
        guard let url = WebDavTools.fileURL(server: config.server, path: config.remotePath) else {
            status = "地址无效"
            return
        }
        checking = true
        defer { checking = false }
        var req = URLRequest(url: url)
        req.httpMethod = "PROPFIND"
        req.setValue("1", forHTTPHeaderField: "Depth")
        if !config.username.isEmpty {
            let auth = Data("\(config.username):\(config.password)".utf8).base64EncodedString()
            req.setValue("Basic \(auth)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse {
                status = (200...299).contains(http.statusCode) ? "连接成功（HTTP \(http.statusCode)）" : "返回 HTTP \(http.statusCode)"
            } else {
                status = "无响应"
            }
        } catch {
            status = "连接失败：\(error.localizedDescription)"
        }
    }
}
