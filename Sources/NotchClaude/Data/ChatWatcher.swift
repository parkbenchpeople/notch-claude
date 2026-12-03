import Cocoa
import ApplicationServices

/// Follows regular chats in the Claude desktop app, which run no hooks.
///
/// The app shows a "Stop response" button while Claude writes and a "Send message"
/// button when it's your turn. We read those buttons through Accessibility, which
/// needs the user's permission (System Settings > Privacy & Security > Accessibility).
///
/// It also tells whether the Claude app is open at all, for "Only while Claude is open".
@MainActor
final class ChatWatcher {
    static let bundleId = "com.anthropic.claudefordesktop"

    enum Phase: Equatable { case none, writing, ready }

    /// The Claude desktop app is running.
    private(set) var appRunning = false
    /// What the chats are doing: writing if any window shows the Stop button.
    private(set) var phase: Phase = .none
    /// The title of the window that is writing (or was, last).
    private(set) var title = ""

    var onChange: (@MainActor () -> Void)?

    private let prefs: Preferences
    private let queue = DispatchQueue(label: "notchclaude.chats", qos: .utility)
    private var timer: Timer?
    private var busy = false
    private var observers: [NSObjectProtocol] = []

    // Only touched on `queue`.
    nonisolated(unsafe) private var probe = Probe()

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    func start() {
        appRunning = Self.claudeApp != nil
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == ChatWatcher.bundleId else { return }
                MainActor.assumeIsolated { self?.appChanged() }
            })
        }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Ask macOS for Accessibility access (shows the system prompt once).
    static func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static var hasAccess: Bool { AXIsProcessTrusted() }

    private static var claudeApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first
    }

    private func appChanged() {
        let running = Self.claudeApp != nil
        guard running != appRunning else { return }
        appRunning = running
        if !running { set(.none, title: "") }
        onChange?()
    }

    private func tick() {
        guard prefs.followChats, let app = Self.claudeApp, Self.hasAccess else {
            if phase != .none { set(.none, title: "") }
            return
        }
        guard !busy else { return }
        busy = true
        let pid = app.processIdentifier
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.probe.look(pid: pid)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy = false
                    guard let result else { return }   // couldn't tell this time: keep what we had
                    self.set(result.writing ? .writing : .ready, title: result.title)
                }
            }
        }
    }

    private func set(_ p: Phase, title t: String) {
        let newTitle = p == .writing ? t : title
        guard p != phase || newTitle != title else { return }
        phase = p
        title = newTitle
        onChange?()
    }
}

/// The Accessibility side. Runs on a background queue, since walking the app's
/// window tree takes a moment.
private final class Probe {
    struct Result { var writing: Bool; var title: String }

    private var pid: pid_t = 0
    private var root: AXUIElement?
    /// The parents of the Stop/Send buttons we found last time. Checking these is cheap.
    private var composers: [AXUIElement] = []
    private var lastFullScan: Double = 0

    func look(pid: pid_t) -> Result? {
        if pid != self.pid || root == nil {
            self.pid = pid
            let r = AXUIElementCreateApplication(pid)
            // Apps built like Claude's only share their buttons once asked to.
            AXUIElementSetAttributeValue(r, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            root = r
            composers = []
            lastFullScan = 0
        }
        guard let root else { return nil }

        // Quick look: the composers we already know.
        if !composers.isEmpty, let r = check(composers) { return r }

        // Full walk, at most every 6 seconds (the tree can hold thousands of elements).
        let now = Date().timeIntervalSince1970
        guard now - lastFullScan > 6 else { return nil }
        lastFullScan = now
        var found: [(button: AXUIElement, writing: Bool)] = []
        var nodes = 0
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 80, nodes < 40000 else { return }
            nodes += 1
            if role(e) == "AXButton", let kind = Self.kind(of: e) {
                found.append((e, kind))
                return
            }
            for c in children(e) { walk(c, depth + 1) }
        }
        for w in (attr(root, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { walk(w, 0) }
        guard !found.isEmpty else { composers = []; return Result(writing: false, title: "") }
        composers = found.compactMap { attr($0.button, kAXParentAttribute).map { $0 as! AXUIElement } }
        let writer = found.first { $0.writing }
        return Result(writing: writer != nil, title: writer.map { windowTitle($0.button) } ?? "")
    }

    /// Look only at the known composers. Nil when they're gone and we need a full walk.
    private func check(_ list: [AXUIElement]) -> Result? {
        var any = false
        for parent in list {
            for c in children(parent) where role(c) == "AXButton" {
                guard let writing = Self.kind(of: c) else { continue }
                any = true
                if writing { return Result(writing: true, title: windowTitle(c)) }
            }
        }
        if !any { composers = [] }
        return any ? Result(writing: false, title: "") : nil
    }

    /// true for "Stop response", false for "Send message", nil for any other button.
    private static func kind(of e: AXUIElement) -> Bool? {
        let label = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute]
            .compactMap { attr(e, $0) as? String }
            .joined(separator: " ")
            .lowercased()
        if label.contains("stop response") { return true }
        if label.contains("send message") { return false }
        return nil
    }

    private func windowTitle(_ e: AXUIElement) -> String {
        guard let w = attr(e, "AXWindow"), let t = attr(w as! AXUIElement, kAXTitleAttribute) as? String else { return "" }
        let clean = t.trimmingCharacters(in: .whitespaces)
        return clean == "Claude" ? "" : clean
    }

    private func role(_ e: AXUIElement) -> String? { attr(e, kAXRoleAttribute) as? String }
    private func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
}

private func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
