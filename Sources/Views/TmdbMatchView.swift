import SwiftUI

/// TMDB 匹配/封面替换（对应 `TmdbCover`）：搜索 TMDB 条目，选一个用其封面与简介。
struct TmdbMatchView: View {
    let video: CmsVideo
    let onApply: (TmdbResult) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var results: [TmdbResult] = []
    @State private var loading = false
    @State private var message: String?
    @State private var query: String = ""

    private let client = TmdbClient()

    var body: some View {
        NavigationStack {
            Group {
                if !client.isConfigured {
                    VStack(spacing: 12) {
                        Image(systemName: "key").font(.system(size: 44)).foregroundStyle(.secondary)
                        Text("尚未配置 TMDB").font(.headline)
                        Text("请先在「我的 → TMDB 设置」填写 API Key。").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if loading {
                    ProgressView("正在搜索 TMDB…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    VStack(spacing: 10) {
                        if let m = message { Text(m).font(.footnote).foregroundStyle(.secondary) }
                        Button("搜索「\(video.name)」") { Task { await search() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(results) { item in
                        Button {
                            onApply(item)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                if let url = client.posterURL(path: item.posterPath) {
                                    AsyncImage(url: url) { phase in
                                        if case .success(let img) = phase { img.resizable().aspectRatio(contentMode: .fill) }
                                    }
                                    .frame(width: 46, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.subheadline).lineLimit(2)
                                    Text("\(item.year) · ★ \(String(format: "%.1f", item.voteAverage))")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(item.overview).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("TMDB 匹配")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "输入片名搜索 TMDB")
            .onSubmit(of: .search) { Task { await search(query: query) } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    private func search(query q: String? = nil) async {
        let keyword = (q ?? video.name).trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return }
        loading = true
        message = nil
        do {
            let list = try await client.search(query: keyword, year: video.year)
            if list.isEmpty {
                // 去掉年份再搜一次
                results = try await client.search(query: keyword)
                message = results.isEmpty ? "未找到匹配条目" : "已忽略年份匹配到 \(results.count) 条"
            } else {
                results = list
            }
        } catch {
            message = "搜索失败：\(error.localizedDescription)"
        }
        loading = false
    }
}
