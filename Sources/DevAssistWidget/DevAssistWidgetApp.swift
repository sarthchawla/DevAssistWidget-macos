import AppKit
import DevAssistCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // v1 is intentionally menu-bar-only and does not show a Dock icon.
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct DevAssistWidgetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appModel = AppModel.live()

    var body: some Scene {
        MenuBarExtra("DevAssist", systemImage: appModel.menuBarSymbol) {
            MenuBarView(model: appModel)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: appModel)
        }
    }
}
