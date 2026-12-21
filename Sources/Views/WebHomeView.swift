import SwiftUI
import WebKit

/// 网页主页（对应 `WebHomeScreenKt` / `webhome`）：在 App 内用 WKWebView 打开自定义网页地址。
struct WebHomeView: View {
    @AppStorage("arcane.webhome.url") private var urlText = ""
    @State private var loadedURL: URL?
    @State private var reloadToken = 0
    @State private var showEditor = false
    @State private var draft = ""
    @State private var errorText: String?

    var body: some View {
        Group {
            if let url = loadedURL {
                WebHomeWebView(url: url, reloadToken: reloadToken)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "globe").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("还没有配置网页主页").font(.headline)
                    Text("可填写任意网页地址（如自定义导航页、在线 HTML 页面），在 App 内以 WebView 打开。")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                    Button("设置网页地址") {
                        draft = urlText
                        showEditor = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("网页主页")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("编辑网页地址") {
                        draft = urlText
                        showEditor = true
                    }
                    Button("刷新") { reloadToken += 1 }
                        .disabled(loadedURL == nil)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            NavigationStack {
                Form {
                    Section {
                        TextField("网页地址，如 https://example.com", text: $draft)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if let e = errorText {
                        Text(e).font(.caption).foregroundStyle(.orange)
                    }
                }
                .navigationTitle("网页主页地址")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showEditor = false; errorText = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            guard let url = WebHomeTools.normalize(draft), WebHomeTools.isLoadable(url) else {
                                errorText = "请输入有效的 HTTP/HTTPS 网页地址"
                                return
                            }
                            urlText = url.absoluteString
                            loadedURL = url
                            errorText = nil
                            showEditor = false
                        }
                    }
                }
            }
        }
        .onAppear {
            if loadedURL == nil {
                loadedURL = WebHomeTools.normalize(urlText)
            }
        }
    }
}

/// WKWebView 的 SwiftUI 包装。
struct WebHomeWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: Int

    final class Coordinator {
        var lastURL: URL?
        var lastToken: Int = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.lastURL = url
        context.coordinator.lastToken = reloadToken
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastURL != url {
            context.coordinator.lastURL = url
            context.coordinator.lastToken = reloadToken
            uiView.load(URLRequest(url: url))
        } else if context.coordinator.lastToken != reloadToken {
            context.coordinator.lastToken = reloadToken
            uiView.reload()
        }
    }
}
