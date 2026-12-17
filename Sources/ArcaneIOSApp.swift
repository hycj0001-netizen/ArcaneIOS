import SwiftUI
import AVFoundation

@main
@MainActor
struct ArcaneIOSApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var modPrefs = ModPrefs.shared

    init() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(modPrefs)
                .preferredColorScheme(modPrefs.globalTheme == "light" ? .light : .dark)
        }
    }
}
