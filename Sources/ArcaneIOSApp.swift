import SwiftUI
import AVFoundation

@main
@MainActor
struct ArcaneIOSApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var modPrefs = ModPrefs.shared
    @StateObject private var downloads = DownloadManager.shared

    init() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    private var theme: ArcaneTheme { ArcaneTheme.from(modPrefs.globalTheme) }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(modPrefs)
                .environmentObject(downloads)
                .background(theme.background.ignoresSafeArea())
                .tint(theme.accent)
                .preferredColorScheme(theme.preferredScheme)
        }
    }
}
