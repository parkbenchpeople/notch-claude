import Cocoa
import SwiftUI

/// Draws the original touchbar-claude mascot with its own renderer, in a flipped NSView
/// (the renderer works top-down, exactly like it did on the Touch Bar).
final class MascotNSView: NSView {
    weak var store: SessionStore?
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
        guard window != nil else { return }   // off screen: draw nothing, cost nothing
        let t = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext, let store else { return }
        Renderer.draw(c, bounds: bounds, scene: MoodEngine.scene(store), compact: true)
    }

    override func removeFromSuperview() {
        timer?.invalidate()
        timer = nil
        super.removeFromSuperview()
    }
}

struct MascotView: NSViewRepresentable {
    @ObservedObject var store: SessionStore

    func makeNSView(context: Context) -> MascotNSView {
        let v = MascotNSView()
        v.store = store
        return v
    }

    func updateNSView(_ v: MascotNSView, context: Context) {
        v.store = store
        v.fps = store.mood == .idle ? 15 : 30
        v.needsDisplay = true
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
            let t: Double = mood == .done ? 3.5 : mood == .working ? 0.35 : 0
            Renderer.draw(c, bounds: r, scene: MascotScene(mood: mood, t: t, title: "", subtitle: ""), compact: true)
            return true
        }
        img.isTemplate = false
        return img
    }
}
