import ScriptableXCore
import SwiftUI

@main
struct ScriptableXApp: App {
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(app)
                .environmentObject(app.settingsStore)
                .environmentObject(app.consoleStore)
                .environmentObject(app.runner)
                .environmentObject(app.editor)
                .onOpenURL { url in
                    Task { @MainActor in
                        app.handle(url: url)
                    }
                }
        }
    }
}
