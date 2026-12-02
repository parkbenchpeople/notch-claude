import Cocoa
import Combine

/// The menu bar icon: a still of the mascot in its current mood, with settings and previews.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private let store: SessionStore
    private let controller: NotchController
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var bag = Set<AnyCancellable>()

    static let authorURL = URL(string: "https://github.com/parkbenchpeople")!
    static let upstreamURL = URL(string: "https://github.com/nokzon/touchbar-claude")!

    private let prefs: Preferences

    init(store: SessionStore, controller: NotchController, prefs: Preferences) {
        self.store = store
        self.controller = controller
        self.prefs = prefs
        super.init()
        item.isVisible = !prefs.hideMenuBarIcon
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let visible = !self.prefs.hideMenuBarIcon
                    if self.item.isVisible != visible { self.item.isVisible = visible }
                }
            }
            .store(in: &bag)
        item.button?.image = MascotIcon.image(store.mood)
        item.button?.toolTip = "Notch Claude"
        item.menu = buildMenu()
        store.$mood
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] m in MainActor.assumeIsolated { self?.item.button?.image = MascotIcon.image(m) } }
            .store(in: &bag)
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        add(menu, "Show details", #selector(showDetails))
        add(menu, "Jump to Claude", #selector(jump))
        menu.addItem(.separator())

        let previewMenu = NSMenu()
        let previews: [(String, Mood)] = [
            ("Ready", .idle), ("Building", .working), ("Needs you", .waiting), ("Done", .done),
            ("Error", .failed), ("Out of tokens", .limited),
        ]
        for (title, m) in previews {
            let it = previewMenu.addItem(withTitle: title, action: #selector(preview(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = m.rawValue
        }
        let sweat = previewMenu.addItem(withTitle: "Sweating", action: #selector(preview(_:)), keyEquivalent: "")
        sweat.target = self
        sweat.representedObject = "sweat"
        let p = menu.addItem(withTitle: "Preview animation", action: nil, keyEquivalent: "")
        menu.setSubmenu(previewMenu, for: p)
        add(menu, "Settings…", #selector(openSettings)).keyEquivalent = ","
        menu.addItem(.separator())

        add(menu, "Made by Parkbench People", #selector(openAuthor))
        add(menu, "Based on Touchbar Claude", #selector(openUpstream))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Notch Claude", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let it = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        it.target = self
        return it
    }

    func menuWillOpen(_ menu: NSMenu) {
        let s = MoodEngine.scene(store)
        statusLine.title = "\(s.title.trimmingCharacters(in: CharacterSet(charactersIn: "."))): \(s.subtitle)"
    }

    // MARK: Actions

    @objc private func showDetails() { controller.peek(seconds: 8) }
    @objc private func jump() { controller.tap() }
    @objc private func openSettings() { SettingsWindow.show() }

    @objc private func preview(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        if raw == "sweat" {
            store.startPreview(.working, sweat: true)
        } else if let m = Mood(rawValue: raw) {
            store.startPreview(m)
        } else {
            return
        }
        controller.peek(seconds: 6)
    }

    @objc private func openAuthor() { NSWorkspace.shared.open(Self.authorURL) }
    @objc private func openUpstream() { NSWorkspace.shared.open(Self.upstreamURL) }
}
