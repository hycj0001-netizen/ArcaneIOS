import SwiftUI
import AVFoundation

@main
@MainActor
struct ArcaneIOSApp: App {
    @StateObject private var appState = AppState()

    init() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
        }
    }
}
