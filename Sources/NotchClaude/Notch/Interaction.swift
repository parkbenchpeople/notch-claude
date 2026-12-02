import Cocoa
import SwiftUI

/// Motion and feel. The numbers come from studying how Atoll tunes its notch
/// (github.com/Ebullioscopic/Atoll); this is our own code, not a copy of theirs.
enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Size changes use (nearly) critically damped springs: fast, no wobble.
    static var open: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.9) }
    static var close: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 1.0) }
    static var convert: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.92) }

    /// The little lift on hover is allowed some bounce.
    static var hover: Animation { reduce ? .easeOut(duration: 0.15) : .bouncy.speed(1.2) }
}

enum Haptics {
    private static var last = Date.distantPast

    /// A light tap, at most once every 300 ms so a twitchy pointer doesn't buzz.
    static func tap(enabled: Bool) {
        guard enabled, Date().timeIntervalSince(last) > 0.3 else { return }
        last = Date()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

extension NSScreen {
    /// The built-in display with the notch, else the main display.
    static var notchScreen: NSScreen {
        screens.first { $0.safeAreaInsets.top > 0 } ?? main ?? screens[0]
    }

    var hasNotch: Bool { safeAreaInsets.top > 0 }

    var notchWidth: CGFloat {
        guard hasNotch, let l = auxiliaryTopLeftArea, let r = auxiliaryTopRightArea else { return 0 }
        return max(0, frame.width - l.width - r.width)
    }

    var notchHeight: CGFloat {
        hasNotch ? safeAreaInsets.top : (frame.maxY - visibleFrame.maxY)
    }
}
