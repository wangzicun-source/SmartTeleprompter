import SwiftUI

@main
struct SmartTeleprompterApp: App {
    @StateObject private var scriptStore = ScriptStore()
    @StateObject private var settings = TeleprompterSettings()

    var body: some Scene {
        WindowGroup {
            CameraRecorderView()
                .environmentObject(scriptStore)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
        }
    }
}
