import NotetakerKit
import SwiftUI

struct NotetakerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("회의노트", id: "main") {
            RootView().environment(delegate.model)
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            UpdateCommands(updates: delegate.updates)
            RecordingCommands(model: delegate.model)
            PlaybackCommands(model: delegate.model)
            TextScaleCommands()
        }

        MenuBarExtra {
            MenuBarMenu().environment(delegate.model)
        } label: {
            MenuBarLabel(model: delegate.model)
        }

        Settings {
            SettingsView(updates: delegate.updates).environment(delegate.model)
        }
    }
}
