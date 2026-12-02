import Cocoa

// Notch Claude: the touchbar-claude mascot, living in the MacBook notch.
// By Parkbench People (https://github.com/parkbenchpeople), based on
// touchbar-claude by Janelle Tan (https://github.com/nokzon/touchbar-claude), MIT licence.

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let prefs = Preferences()
    lazy var store = SessionStore(prefs: prefs)
    var controller: NotchController!
    var menuBar: MenuBar!

    func applicationDidFinishLaunching(_ n: Notification) {
        store.start()
        controller = NotchController(store: store, prefs: prefs)
        controller.start()
        menuBar = MenuBar(store: store, controller: controller, prefs: prefs)
    }

    /// Opened again from Applications or Spotlight while running: show Settings.
    /// This is the way back in when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.show()
        return false
    }

    func applicationWillTerminate(_ n: Notification) {
        store.stop()   // any permission question still open goes back to the terminal
    }
}

@main
enum NotchClaudeMain {
    @MainActor private static var delegate: AppDelegate?

    @MainActor static func main() {
        let app = NSApplication.shared
        let d = AppDelegate()
        delegate = d                      // NSApplication only keeps a weak reference
        app.delegate = d
        app.setActivationPolicy(.accessory)   // no Dock icon, just the notch and the menu bar
        app.run()
    }
}
