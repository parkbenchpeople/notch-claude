import Cocoa
import Combine
import SwiftUI
import DynamicNotchKit

/// Decides what the notch shows (hidden, compact or expanded) and handles hover, clicks and swipes.
@MainActor
final class NotchController: ObservableObject {
    enum Presentation { case hidden, compact, expanded }

    let store: SessionStore
    let prefs: Preferences

    @Published private(set) var presentation: Presentation = .hidden
    /// True while the pointer is on the notch (after the false-exit guard).
    @Published private(set) var isHovering = false
    /// Pulls the mascot down a little while you swipe, so you can feel the gesture working.
    @Published private(set) var gestureNudge: CGFloat = 0

    // Measured by the views, used to tell whether the pointer is really still on the notch.
    var expandedSize: CGSize = .zero
    var leadingWidth: CGFloat = 0
    var trailingWidth: CGFloat = 0

    private var notch: DynamicNotch<ExpandedView, CompactLeadingView, CompactTrailingView>!
    private var screen: NSScreen
    private var bag = Set<AnyCancellable>()
    private var rawHover = false
    private var lastMood: Mood

    private var applyTask: Task<Void, Never>?
    private var hoverTask: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?
    private var exitWatchdog: Task<Void, Never>?
    private var hoverOpenSuppressed = false

    private var scrollMonitor: Any?
    private var scrollAccum: CGFloat = 0

    // Permission questions: when each was first shown, and which ones you swiped away.
    private var permissionSeen: [String: Double] = [:]
    private var permissionDismissed = Set<String>()

    init(store: SessionStore, prefs: Preferences) {
        self.store = store
        self.prefs = prefs
        self.screen = NSScreen.notchScreen
        self.lastMood = store.mood

        notch = DynamicNotch(hoverBehavior: [.keepVisible, .increaseShadow], style: .auto) {
            ExpandedView(store: store, controller: self)
        } compactLeading: {
            CompactLeadingView(store: store, controller: self)
        } compactTrailing: {
            CompactTrailingView(store: store, controller: self)
        }
        notch.transitionConfiguration = DynamicNotchTransitionConfiguration(
            openingAnimation: Motion.open,
            closingAnimation: Motion.close,
            conversionAnimation: Motion.convert,
            skipIntermediateHides: true   // morph between compact and expanded instead of closing in between
        )
    }

    func start() {
        // DynamicNotchKit reports hover through objectWillChange; read the new value right after.
        notch.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.syncHover() } }
            .store(in: &bag)

        store.$mood
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] m in MainActor.assumeIsolated { self?.moodChanged(m) } }
            .store(in: &bag)

        store.$permissions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] list in MainActor.assumeIsolated { self?.permissionsChanged(list) } }
            .store(in: &bag)

        // Claude opened or closed: show or hide the notch view.
        store.$sessions
            .map(\.isEmpty)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.settingsChanged() } }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.store.settingsChanged()
                    self?.settingsChanged()
                    self?.store.refresh()
                }
            }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(400), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.screensChanged() } }
            .store(in: &bag)

        installScrollMonitor()
        apply(resting)
    }

    // MARK: Presentation

    /// What the notch shows when nothing is going on.
    var resting: Presentation {
        if prefs.onlyWhenRunning && store.sessions.isEmpty && !store.isPreview { return .hidden }
        return prefs.hideWhenIdle && store.mood == .idle ? .hidden : .compact
    }

    /// A permission question is open and you haven't swiped it away: keep the notch open.
    private var holdOpen: Bool {
        store.permissions.contains { !permissionDismissed.contains($0.id) }
    }

    private func apply(_ p: Presentation, force: Bool = false) {
        guard force || p != presentation else { return }
        presentation = p
        applyTask?.cancel()
        let n = notch!, s = screen
        applyTask = Task { @MainActor in
            switch p {
            case .expanded: await n.expand(on: s)
            case .compact: await n.compact(on: s)
            case .hidden: await n.hide()
            }
        }
    }

    func open() {
        hoverTask?.cancel()
        apply(.expanded)
    }

    func close() {
        peekTask?.cancel()
        peekTask = nil
        for r in store.permissions { permissionDismissed.insert(r.id) }
        apply(resting)
    }

    /// Settings changed: show or hide the compact view to match.
    func settingsChanged() {
        if presentation != .expanded { apply(resting) }
        else if store.sessions.isEmpty && prefs.onlyWhenRunning && !isHovering && peekTask == nil && !holdOpen { apply(resting) }
    }

    /// Open for a while, then go back to resting unless the pointer is on the notch.
    func peek(seconds: Double) {
        peekTask?.cancel()
        apply(.expanded)
        peekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            self.peekTask = nil
            if !self.isHovering && !self.holdOpen { self.apply(self.resting) }
        }
    }

    private func moodChanged(_ m: Mood) {
        defer { lastMood = m }
        guard m != lastMood else { return }
        if isHovering {
            if presentation == .hidden { apply(.compact) }
            return
        }
        if holdOpen {
            open()
        } else if prefs.peekOnChange, [.waiting, .done, .failed, .limited].contains(m) {
            peek(seconds: m == .done ? 3 : 5)
        } else if peekTask == nil, presentation != .expanded {
            apply(resting)
        } else if presentation == .hidden {
            apply(resting)
        }
    }

    private func screensChanged() {
        screen = NSScreen.notchScreen
        // DynamicNotchKit rebuilds its window on the first screen when displays change.
        // Hide and show again so it comes back on the screen with the notch.
        let target = presentation
        let n = notch!
        applyTask?.cancel()
        applyTask = Task { @MainActor [weak self] in
            await n.hide()
            guard let self, !Task.isCancelled else { return }
            self.presentation = .hidden
            self.apply(target == .hidden ? self.resting : target)
        }
    }

    // MARK: Permissions

    func permissionShownAt(_ id: String) -> Double {
        permissionSeen[id] ?? Date().timeIntervalSince1970
    }

    private func permissionsChanged(_ list: [PermissionRequest]) {
        let now = Date().timeIntervalSince1970
        var isNew = false
        for r in list where permissionSeen[r.id] == nil {
            permissionSeen[r.id] = now
            isNew = true
        }
        let ids = Set(list.map(\.id))
        permissionSeen = permissionSeen.filter { ids.contains($0.key) }
        permissionDismissed = permissionDismissed.filter { ids.contains($0) }
        if isNew {
            Haptics.tap(enabled: prefs.haptics)
            peekTask?.cancel()
            peekTask = nil
            hoverOpenSuppressed = false
            apply(.expanded)
        } else if list.isEmpty, presentation == .expanded, !isHovering, peekTask == nil {
            apply(resting)
        }
    }

    func answer(_ r: PermissionRequest, allow: Bool?) {
        Haptics.tap(enabled: prefs.haptics)
        store.answer(r, allow: allow)
        if allow == nil { store.activate(store.sessions.first { $0.id == r.sessionId }) }
        if !holdOpen && !isHovering { apply(resting) }
    }

    // MARK: Clicks

    /// Click on the compact notch or the expanded header: jump to the session.
    func tap(_ session: Session? = nil) {
        Haptics.tap(enabled: prefs.haptics)
        store.activate(session)
    }

    // MARK: Hover (intent delay + false-exit guard)

    private func syncHover() {
        let h = notch.isHovering
        guard h != rawHover else { return }
        rawHover = h
        handleHover(h)
    }

    private func handleHover(_ hovering: Bool) {
        // When the notch grows, macOS swaps the tracking area under a pointer that never moved
        // and reports that as leaving. Ignore exits while the pointer is still on the notch.
        if !hovering, pointerOnNotch() {
            startExitWatchdog()
            return
        }
        hoverTask?.cancel()

        if hovering {
            stopExitWatchdog()
            withAnimation(Motion.hover) { isHovering = true }
            if presentation != .expanded { Haptics.tap(enabled: prefs.haptics) }
            guard presentation != .expanded, prefs.openOnHover, !hoverOpenSuppressed else { return }
            // Intent: only open when the pointer rests, not when it passes by.
            hoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(self?.prefs.hoverDelay ?? 0.3))
                guard let self, !Task.isCancelled, self.isHovering else { return }
                self.open()
            }
        } else {
            // A short grace period before closing.
            hoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                if self.pointerOnNotch() { self.startExitWatchdog(); return }
                self.finishExit()
            }
        }
    }

    private func finishExit() {
        stopExitWatchdog()
        withAnimation(Motion.hover) { isHovering = false }
        hoverOpenSuppressed = false
        scrollAccum = 0
        if gestureNudge != 0 { withAnimation(.smooth) { gestureNudge = 0 } }
        guard presentation == .expanded, !holdOpen else { return }
        peekTask?.cancel()
        peekTask = nil
        apply(resting)
    }

    /// After an ignored exit, AppKit won't report the real exit any more, so watch the pointer.
    /// Two samples in a row off the notch (80 ms apart) count as really leaving.
    private func startExitWatchdog() {
        guard exitWatchdog == nil else { return }
        exitWatchdog = Task { @MainActor [weak self] in
            var outside = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, !Task.isCancelled else { return }
                if self.rawHover { self.exitWatchdog = nil; return }   // DynamicNotchKit saw it come back
                if self.pointerOnNotch() { outside = 0; continue }
                outside += 1
                if outside >= 2 {
                    self.exitWatchdog = nil
                    self.finishExit()
                    return
                }
            }
        }
    }

    private func stopExitWatchdog() {
        exitWatchdog?.cancel()
        exitWatchdog = nil
    }

    /// Whether the pointer is on the black notch shape, worked out from the sizes the views report
    /// and the way DynamicNotchKit lays them out.
    private func pointerOnNotch() -> Bool {
        let m = NSEvent.mouseLocation
        let f = screen.frame
        let tolerance: CGFloat = 4
        let rect: CGRect
        switch presentation {
        case .hidden:
            return false
        case .expanded:
            // content + 15 pt insets left/right/bottom + 15 pt corner padding, below the notch
            let w = max(expandedSize.width + 60, screen.notchWidth + 30)
            let h = screen.notchHeight + expandedSize.height + 15
            rect = CGRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h)
        case .compact:
            guard screen.hasNotch else { return false }
            let lead = leadingWidth + 8, trail = trailingWidth + 8
            let w = screen.notchWidth + lead + trail + 12
            let h = max(screen.notchHeight, f.maxY - screen.visibleFrame.maxY)
            let shift = (trail - lead) / 2
            rect = CGRect(x: f.midX - w / 2 + shift, y: f.maxY - h, width: w, height: h)
        }
        return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(m)
    }

    // MARK: Swipe

    private func installScrollMonitor() {
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.handleScroll(event) }
            return event
        }
    }

    private func handleScroll(_ e: NSEvent) {
        guard prefs.gestures, isHovering, e.hasPreciseScrollingDeltas else { return }
        if e.phase == .began { scrollAccum = 0 }
        if e.phase == .ended || e.phase == .cancelled {
            scrollAccum = 0
            withAnimation(.smooth) { gestureNudge = 0 }
            return
        }
        guard e.momentumPhase.isEmpty else { return }   // ignore the coasting after the fingers lift

        // Positive means the fingers move down, whatever the "natural scrolling" setting.
        let dy = e.isDirectionInvertedFromDevice ? e.scrollingDeltaY : -e.scrollingDeltaY
        scrollAccum += dy
        let threshold = prefs.swipeThreshold

        if presentation != .expanded {
            withAnimation(.smooth) { gestureNudge = max(0, min(4, scrollAccum / threshold * 4)) }
            if scrollAccum > threshold {
                scrollAccum = 0
                withAnimation(.smooth) { gestureNudge = 0 }
                Haptics.tap(enabled: prefs.haptics)
                peekTask?.cancel()
                peekTask = nil
                open()
            }
        } else if scrollAccum < -threshold {
            scrollAccum = 0
            Haptics.tap(enabled: prefs.haptics)
            hoverOpenSuppressed = true   // don't pop open again until the pointer leaves
            close()
        }
    }
}
