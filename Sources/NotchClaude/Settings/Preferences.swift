import Foundation

/// User settings, stored in UserDefaults. All of them can be changed from the menu bar icon.
final class Preferences {
    private let d = UserDefaults.standard

    private func bool(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) as? Bool ?? fallback }

    /// Hide the notch view completely while Claude is Ready (only show when something happens).
    var hideWhenIdle: Bool {
        get { bool("hideWhenIdle", false) }
        set { d.set(newValue, forKey: "hideWhenIdle") }
    }

    /// Pop the notch open for a few seconds when Claude needs you or finishes.
    var peekOnChange: Bool {
        get { bool("peekOnChange", true) }
        set { d.set(newValue, forKey: "peekOnChange") }
    }

    /// Open the details when the pointer rests on the notch.
    var openOnHover: Bool {
        get { bool("openOnHover", true) }
        set { d.set(newValue, forKey: "openOnHover") }
    }

    /// Two-finger swipe down on the notch opens it, swipe up closes it.
    var gestures: Bool {
        get { bool("gestures", true) }
        set { d.set(newValue, forKey: "gestures") }
    }

    var haptics: Bool {
        get { bool("haptics", true) }
        set { d.set(newValue, forKey: "haptics") }
    }

    /// How long the pointer has to rest on the notch before it opens (Atoll uses 0.3 s too).
    var hoverDelay: Double {
        get { d.object(forKey: "hoverDelay") as? Double ?? 0.3 }
        set { d.set(newValue, forKey: "hoverDelay") }
    }

    /// How far (in scroll points) a swipe has to travel to open or close.
    var swipeThreshold: CGFloat {
        get { CGFloat(d.object(forKey: "swipeThreshold") as? Double ?? 200) }
        set { d.set(Double(newValue), forKey: "swipeThreshold") }
    }
}
