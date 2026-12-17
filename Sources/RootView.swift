import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("首页", systemImage: "house.fill") }
            LiveView()
                .tabItem { Label("直播", systemImage: "tv.fill") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            MineView()
                .tabItem { Label("我的", systemImage: "person.fill") }
        }
        .tint(Color.accentColor)
    }
}

struct HomeView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Arcane")
                        .font(.largeTitle.bold())
                    Text("在「我的 → 订阅管理」里添加 TVBox / FongMi 订阅地址后，这里会显示导航分类与推荐内容。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("首页")
        }
    }
}

struct LiveView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Image(systemName: "tv")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("直播")
                    .font(.headline)
                Text("添加订阅后显示直播频道")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("直播")
        }
    }
}

struct SearchView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationStack {
            List {
                if appState.searchText.isEmpty {
                    Text("输入关键字搜索订阅源内容")
                        .foregroundStyle(.secondary)
                } else {
                    Text("搜索：\(appState.searchText)")
                }
            }
            .searchable(text: $appState.searchText, prompt: "搜索影片、剧集")
            .navigationTitle("搜索")
        }
    }
}

struct MineView: View {
    @EnvironmentObject private var appState: AppState
    @State private var name = ""
    @State private var url = ""
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            List {
                Section("订阅管理") {
                    if appState.subscriptions.isEmpty {
                        Text("还没有订阅").foregroundStyle(.secondary)
                    }
                    ForEach(appState.subscriptions) { sub in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sub.name).font(.headline)
                            Text(sub.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .onDelete(perform: appState.removeSubscriptions)
                    Button {
                        showAdd = true
                    } label: {
                        Label("添加订阅", systemImage: "plus")
                    }
                }
                Section("关于") {
                    LabeledContent("应用", value: "Arcane mod")
                    LabeledContent("版本", value: "1.0.60beta107")
                }
            }
            .navigationTitle("我的")
            .sheet(isPresented: $showAdd) {
                NavigationStack {
                    Form {
                        TextField("名称（可选）", text: $name)
                        TextField("订阅地址 http(s)://", text: $url)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .navigationTitle("添加订阅")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showAdd = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                appState.addSubscription(name: name, url: url)
                                name = ""; url = ""
                                showAdd = false
                            }
                            .disabled(url.isEmpty)
                        }
                    }
                }
            }
        }
    }
}
