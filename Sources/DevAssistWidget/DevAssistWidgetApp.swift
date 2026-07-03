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
        MenuBarExtra {
            MenuBarView(model: appModel)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: appModel.menuBarSymbol)
                if let badgeText = appModel.menuBarBadgeText {
                    Text(badgeText)
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: appModel)
        }
    }
}
