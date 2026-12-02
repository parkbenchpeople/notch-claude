import Cocoa
import SwiftUI

/// Draws a mascot scene with the original touchbar-claude renderer, in a flipped NSView
/// (the renderer works top-down, exactly like it did on the Touch Bar).
final class MascotNSView: NSView {
    /// Asked for the scene every frame.
    var scene: (@MainActor () -> MascotScene)?
    private var timer: Timer?

    /// Frames per second. Ready only breathes and blinks, so it gets fewer frames.
    var fps: Double = 30 {
        didSet { if fps != oldValue { restartTimer() } }
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    /// Let clicks fall through to the SwiftUI view around it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restartTimer()
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = nil
        guard window != nil, fps > 0 else { return }   // off screen: draw nothing, cost nothing
        let t = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext, let scene else { return }
        Renderer.draw(c, bounds: bounds, scene: scene(), compact: true)
    }

    override func removeFromSuperview() {
        timer?.invalidate()
        timer = nil
        super.removeFromSuperview()
    }
}

/// Claude's own mascot, following the store's mood.
struct MascotView: NSViewRepresentable {
    @ObservedObject var store: SessionStore

    func makeNSView(context: Context) -> MascotNSView {
        let v = MascotNSView()
        update(v)
        return v
    }

    func updateNSView(_ v: MascotNSView, context: Context) {
        update(v)
        v.needsDisplay = true
    }

    private func update(_ v: MascotNSView) {
        let store = store
        v.scene = { MoodEngine.scene(store) }
        v.fps = store.mood == .idle || store.mood == .limited ? 15 : 30
    }
}

/// A small helper mascot for a subagent: always hammering, in its own colour.
struct HelperMascotView: NSViewRepresentable {
    var helper: Subagent

    func makeNSView(context: Context) -> MascotNSView {
        let v = MascotNSView()
        update(v)
        return v
    }

    func updateNSView(_ v: MascotNSView, context: Context) { update(v) }

    private func update(_ v: MascotNSView) {
        let start = helper.started
        let tint = Palette.helper(helper.colorIndex)
        // Offset each helper's swing a little so they don't all hammer in step.
        let phase = Double(helper.colorIndex) * 0.23
        v.scene = {
            MascotScene(mood: .working, t: Date().timeIntervalSince1970 - start + phase,
                        title: "", subtitle: "", tint: tint)
        }
        v.fps = 20
    }
}

extension MascotView {
    /// The mascot needs about 1.5 times its height in width (arm, hammer and flag stick out).
    static func size(height: CGFloat) -> CGSize { CGSize(width: (height * 1.5).rounded(), height: height) }
}

/// A small still frame of the mascot for the menu bar icon.
enum MascotIcon {
    static func image(_ mood: Mood) -> NSImage {
        let img = NSImage(size: NSSize(width: 26, height: 18), flipped: true) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            // A moment in each animation that reads well as a still.
            let t: Double = mood == .done ? 3.5 : mood == .working ? 0.35 : mood == .failed ? 1.2 : 0
            Renderer.draw(c, bounds: r, scene: MascotScene(mood: mood, t: t, title: "", subtitle: ""), compact: true)
            return true
        }
        img.isTemplate = false
        return img
    }
}
