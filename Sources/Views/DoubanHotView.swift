import SwiftUI

/// 豆瓣热榜（对应 `DoubanHot`）：展示豆瓣电影榜单，可按片名在已配置站源里搜索。
struct DoubanHotView: View {
    @EnvironmentObject private var appState: AppState
    @State private var items: [DoubanItem] = []
    @State private var searchText = ""
    @State private var message: String?

    var body: some View {
        List {
            if items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "flame").font(.system(size: 44)).foregroundStyle(.orange)
                    Text("豆瓣热榜").font(.headline)
                    Text("粘贴豆瓣榜单页 HTML 即可解析热榜条目，并按片名在已配置站源中搜索播放。")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                    Button("导入榜单 HTML") { showImport = true }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(items) { item in
                HStack(spacing: 10) {
                    Text("\(item.rank)").font(.headline).foregroundStyle(item.rank <= 3 ? Color.orange : .secondary).frame(width: 24)
                    AsyncImage(url: URL(string: item.cover)) { phase in
                        if case .success(let img) = phase { img.resizable().aspectRatio(contentMode: .fill) }
                    }
                    .frame(width: 46, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.subheadline).lineLimit(2)
                        HStack(spacing: 4) {
                            Text(item.rating).font(.caption).foregroundStyle(.orange)
                            Text("★").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    Button {
                        searchText = item.title
                        Task { await appState.search(item.title) }
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                }
            }
            if let m = message { Text(m).font(.caption).foregroundStyle(.secondary) }
        }
        .navigationTitle("豆瓣热榜")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("导入 HTML") { showImport = true }
            }
        }
        .sheet(isPresented: $showImport) {
            NavigationStack {
                Form {
                    TextEditor(text: $htmlInput).frame(minHeight: 220).font(.caption)
                    if let m = message { Text(m).font(.caption).foregroundStyle(.orange) }
                }
                .navigationTitle("粘贴豆瓣榜单 HTML")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showImport = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("解析") {
                            let parsed = DoubanTools.parseHotHTML(htmlInput)
                            if parsed.isEmpty {
                                message = "未解析出榜单条目（需要豆瓣榜单页 HTML）"
                            } else {
                                items = parsed
                                message = "已解析 \(parsed.count) 条"
                                showImport = false
                            }
                        }
                    }
                }
            }
        }
    }

    @State private var showImport = false
    @State private var htmlInput = ""
}
