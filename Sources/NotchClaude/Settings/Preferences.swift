import Foundation

/// UserDefaults keys. The settings window binds to the same keys with @AppStorage.
enum PrefKey {
    static let onlyWhenRunning = "onlyWhenRunning"
    static let hideWhenIdle = "hideWhenIdle"
    static let peekOnChange = "peekOnChange"
    static let openOnHover = "openOnHover"
    static let gestures = "gestures"
    static let haptics = "haptics"
    static let hoverDelay = "hoverDelay"
    static let swipeThreshold = "swipeThreshold"

    static let permissionButtons = "permissionButtons"
    static let permissionWait = "permissionWait"
    static let errorState = "errorState"
    static let outOfTokensState = "outOfTokensState"
    static let sweat = "sweat"
    static let subagents = "subagents"
    static let taskProgress = "taskProgress"
    static let usageRings = "usageRings"
    static let compactRing = "compactRing"
    static let hideMenuBarIcon = "hideMenuBarIcon"
    static let followChats = "followChats"
}

/// User settings, stored in UserDefaults. Read live, so a change in the settings window applies at once.
final class Preferences {
    static let defaults: [String: Any] = [
        PrefKey.onlyWhenRunning: true,
        PrefKey.hideWhenIdle: false,
        PrefKey.peekOnChange: true,
        PrefKey.openOnHover: true,
        PrefKey.gestures: true,
        PrefKey.haptics: true,
        PrefKey.hoverDelay: 0.3,          // Atoll uses 0.3 s too
        PrefKey.swipeThreshold: 200.0,

        PrefKey.permissionButtons: true,
        PrefKey.permissionWait: 60,
        PrefKey.errorState: true,
        PrefKey.outOfTokensState: true,
        PrefKey.sweat: true,
        PrefKey.subagents: true,
        PrefKey.taskProgress: true,
        PrefKey.usageRings: true,
        PrefKey.compactRing: false,
        PrefKey.hideMenuBarIcon: false,
        PrefKey.followChats: true,
    ]

    private let d = UserDefaults.standard

    init() {
        d.register(defaults: Self.defaults)
    }

    private func flag(_ key: String) -> Bool { d.bool(forKey: key) }

    /// Only show the notch view while Claude is open: the Claude app, or a Claude Code session.
    var onlyWhenRunning: Bool { flag(PrefKey.onlyWhenRunning) }

    /// Hide the notch view while Claude is Ready (only show when something happens).
    var hideWhenIdle: Bool { flag(PrefKey.hideWhenIdle) }

    /// Pop the notch open when Claude needs you, finishes, hits an error or runs out of tokens.
    var peekOnChange: Bool { flag(PrefKey.peekOnChange) }

    var openOnHover: Bool { flag(PrefKey.openOnHover) }
    var gestures: Bool { flag(PrefKey.gestures) }
    var haptics: Bool { flag(PrefKey.haptics) }
    var hoverDelay: Double { d.double(forKey: PrefKey.hoverDelay) }
    var swipeThreshold: CGFloat { CGFloat(d.double(forKey: PrefKey.swipeThreshold)) }

    var permissionButtons: Bool { flag(PrefKey.permissionButtons) }
    /// Seconds Claude waits for an answer in the notch before asking in the terminal.
    var permissionWait: Int { min(290, max(10, d.integer(forKey: PrefKey.permissionWait))) }
    var errorState: Bool { flag(PrefKey.errorState) }
    var outOfTokensState: Bool { flag(PrefKey.outOfTokensState) }
    var sweat: Bool { flag(PrefKey.sweat) }
    var subagents: Bool { flag(PrefKey.subagents) }
    var taskProgress: Bool { flag(PrefKey.taskProgress) }
    var usageRings: Bool { flag(PrefKey.usageRings) }
    var compactRing: Bool { flag(PrefKey.compactRing) }
    /// Open the app again (Applications, Spotlight) to get to Settings when the icon is hidden.
    var hideMenuBarIcon: Bool { flag(PrefKey.hideMenuBarIcon) }
    /// Follow regular chats in the Claude app (needs Accessibility access).
    var followChats: Bool { flag(PrefKey.followChats) }
}
