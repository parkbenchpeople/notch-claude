import Cocoa
import Combine

/// The menu bar icon: a still of the mascot in its current mood, with settings and previews.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private let store: SessionStore
    private let controller: NotchController
    private let prefs: Preferences
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var bag = Set<AnyCancellable>()

    static let authorURL = URL(string: "https://github.com/parkbenchpeople")!
    static let upstreamURL = URL(string: "https://github.com/nokzon/touchbar-claude")!

    init(store: SessionStore, controller: NotchController, prefs: Preferences) {
        self.store = store
        self.controller = controller
        self.prefs = prefs
        super.init()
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

        toggle(menu, "Show in notch while Ready", !prefs.hideWhenIdle, #selector(toggleIdle(_:)))
        toggle(menu, "Pop open when Claude needs you or is done", prefs.peekOnChange, #selector(togglePeek(_:)))
        toggle(menu, "Open on hover", prefs.openOnHover, #selector(toggleHover(_:)))
        toggle(menu, "Swipe down to open, up to close", prefs.gestures, #selector(toggleGestures(_:)))
        toggle(menu, "Haptic feedback", prefs.haptics, #selector(toggleHaptics(_:)))
        menu.addItem(.separator())

        let previewMenu = NSMenu()
        for (title, m) in [("Ready", Mood.idle), ("Building", .working), ("Needs you", .waiting), ("Done", .done)] {
            let it = previewMenu.addItem(withTitle: title, action: #selector(preview(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = m.rawValue
        }
        let p = menu.addItem(withTitle: "Preview animation", action: nil, keyEquivalent: "")
        menu.setSubmenu(previewMenu, for: p)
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

    private func toggle(_ menu: NSMenu, _ title: String, _ on: Bool, _ action: Selector) {
        add(menu, title, action).state = on ? .on : .off
    }

    func menuWillOpen(_ menu: NSMenu) {
        let s = MoodEngine.scene(store)
        statusLine.title = "\(s.title.trimmingCharacters(in: CharacterSet(charactersIn: "."))): \(s.subtitle)"
    }

    // MARK: Actions

    @objc private func showDetails() { controller.peek(seconds: 8) }
    @objc private func jump() { controller.tap() }

    @objc private func toggleIdle(_ sender: NSMenuItem) {
        prefs.hideWhenIdle.toggle()
        sender.state = prefs.hideWhenIdle ? .off : .on
        controller.settingsChanged()
    }

    @objc private func togglePeek(_ sender: NSMenuItem) {
        prefs.peekOnChange.toggle()
        sender.state = prefs.peekOnChange ? .on : .off
    }

    @objc private func toggleHover(_ sender: NSMenuItem) {
        prefs.openOnHover.toggle()
        sender.state = prefs.openOnHover ? .on : .off
    }

    @objc private func toggleGestures(_ sender: NSMenuItem) {
        prefs.gestures.toggle()
        sender.state = prefs.gestures ? .on : .off
    }

    @objc private func toggleHaptics(_ sender: NSMenuItem) {
        prefs.haptics.toggle()
        sender.state = prefs.haptics ? .on : .off
    }

    @objc private func preview(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = Mood(rawValue: raw) else { return }
        store.startPreview(m)
        controller.peek(seconds: 6)
    }

    @objc private func openAuthor() { NSWorkspace.shared.open(Self.authorURL) }
    @objc private func openUpstream() { NSWorkspace.shared.open(Self.upstreamURL) }
}
