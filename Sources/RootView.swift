import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var modPrefs: ModPrefs

    private var theme: ArcaneTheme { ArcaneTheme.from(modPrefs.globalTheme) }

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
        .tint(theme.accent)
    }
}
