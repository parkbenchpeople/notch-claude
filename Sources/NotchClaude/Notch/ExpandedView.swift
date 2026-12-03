import SwiftUI

/// The open notch: big mascot, what Claude is doing, details, and other sessions.
struct ExpandedView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: NotchController

    static let width: CGFloat = 380

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { _ in
            VStack(alignment: .leading, spacing: 12) {
                if let r = store.permissions.first {
                    PermissionCard(request: r, store: store, controller: controller,
                                   project: projectLabel(for: r.sessionId), more: store.permissions.count - 1)
                }
                header
                sessionLink
                stateDetail
                details
                tasks
                helpers
                sessionList
            }
            .frame(width: Self.width, alignment: .leading)
        }
        .foregroundStyle(.white)
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { controller.expandedSize = $0 }
    }

    private func projectLabel(for sid: String) -> String {
        guard let s = store.sessions.first(where: { $0.id == sid }) else { return "" }
        return store.displayName(for: s)
    }

    // MARK: Header

    private var header: some View {
        let scene = MoodEngine.scene(store)
        let size = MascotView.size(height: 40)
        return HStack(spacing: 12) {
            MascotView(store: store)
                .frame(width: size.width, height: size.height)
            VStack(alignment: .leading, spacing: 2) {
                Text(scene.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(scene.mood == .idle ? Color.white : MoodEngine.color(scene.mood))
                    .lineLimit(1)
                Text(scene.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                RoundIconButton(symbol: "gearshape", size: 13, help: "Settings") {
                    SettingsWindow.show()
                }
                RoundIconButton(symbol: "arrow.up.forward.app", size: 15, help: "Jump to Claude") {
                    controller.tap()
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { controller.tap() }
    }

    // MARK: Session name: click to go there

    @ViewBuilder private var sessionLink: some View {
        if let s = store.focusSession {
            let name = store.displayName(for: s)
            let d = store.details(for: s.id).0
            let project = d?.project ?? ""
            let branch = d?.branch ?? ""
            let st = store.status(for: s.id)
            Button { controller.tap(s) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    Text(name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if !project.isEmpty && project != name {
                        Text(project)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    if !branch.isEmpty {
                        Label(branch, systemImage: "arrow.triangle.branch")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let st, st.linesAdded + st.linesRemoved > 0 {
                        HStack(spacing: 4) {
                            Text("+\(st.linesAdded)").foregroundStyle(Palette.green)
                            Text("−\(st.linesRemoved)").foregroundStyle(Palette.red)
                        }
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.07)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Go to this session")
        }
    }

    // MARK: Error and out-of-tokens details

    @ViewBuilder private var stateDetail: some View {
        if store.mood == .limited {
            HStack(spacing: 8) {
                Image(systemName: "moon.zzz.fill").foregroundStyle(Palette.moon)
                if let r = store.limitReset {
                    Text("Your limit resets at \(MoodEngine.clock(r)), in \(MoodEngine.duration(r - Date().timeIntervalSince1970, seconds: false)).")
                } else {
                    Text("You've hit your usage limit. Claude can carry on when it resets.")
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.75))
        } else if store.mood == .failed,
                  let f = store.sessions(in: "failed").compactMap({ store.extras[$0.id]?.failure }).max(by: { $0.at < $1.at }),
                  !f.detail.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.red)
                Text(f.detail)
                    .lineLimit(3)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .font(.system(size: 12))
        }
    }

    // MARK: Details: model, context, usage rings

    @ViewBuilder private var details: some View {
        let info = store.details(for: store.focusSession?.id)
        let d = info.0
        let l = info.1
        let showRings = store.prefs.usageRings && store.usage != nil
        HStack(alignment: .center, spacing: 18) {
            if let d, !d.model.isEmpty {
                Chip(label: d.effort.isEmpty ? "MODEL" : "MODEL · \(d.effort.uppercased())", value: d.modelName)
            }
            if let d, d.contextTokens > 0 {
                if let limit = l?.contextLimit {
                    Chip(label: "CONTEXT",
                         value: "\(compactTokens(d.contextTokens))/\(compactTokens(limit))",
                         pct: Double(d.contextTokens) / Double(limit))
                } else {
                    Chip(label: "CONTEXT", value: compactTokens(d.contextTokens))
                }
            }
            Spacer(minLength: 0)
            if showRings, let u = store.usage {
                if let used = u.fiveHour {
                    RingChip(label: "5 HOURS", pct: used / 100, reset: u.fiveReset)
                }
                if let used = u.week {
                    RingChip(label: "WEEK", pct: used / 100, reset: u.weekReset)
                }
            }
        }
    }

    // MARK: Tasks

    @ViewBuilder private var tasks: some View {
        if store.prefs.taskProgress, let s = store.focusSession, let x = store.extras[s.id], !x.tasks.isEmpty {
            let window = Self.stepWindow(x)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("STEPS")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    Text("\(x.taskDone)/\(x.tasks.count)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
                GaugeBar(pct: Double(x.taskDone) / Double(x.tasks.count), width: Self.width, color: Palette.clay)
                    .padding(.bottom, 2)
                ForEach(window.items, id: \.id) { step in
                    StepRow(step: step, current: step.id == x.currentTask?.id)
                }
                if window.more > 0 {
                    Text("+\(window.more) more")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.leading, 22)
                }
            }
        }
    }

    /// Up to five steps, around the one Claude is on.
    static func stepWindow(_ x: SessionExtras) -> (items: [TaskItem], more: Int) {
        let all = x.tasks, n = 5
        guard all.count > n else { return (all, 0) }
        let cur = all.firstIndex { $0.id == x.currentTask?.id } ?? all.count - 1
        let start = max(0, min(cur - 1, all.count - n))
        return (Array(all[start..<(start + n)]), all.count - n)
    }

    // MARK: Subagents

    @ViewBuilder private var helpers: some View {
        let list = store.prefs.subagents ? store.subagents : []
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("HELPERS")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                FlowRow(spacing: 10) {
                    ForEach(list.prefix(8)) { h in
                        HStack(spacing: 4) {
                            HelperMascotView(helper: h)
                                .frame(width: 21, height: 14)
                            Text(h.type)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color(cgColor: Palette.helper(h.colorIndex)))
                                .lineLimit(1)
                        }
                    }
                    if list.count > 8 {
                        Text("+\(list.count - 8) more")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
        }
    }

    // MARK: Other sessions

    @ViewBuilder private var sessionList: some View {
        let list = store.active
        if list.count > 1 {
            VStack(alignment: .leading, spacing: 2) {
                Text("SESSIONS")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.bottom, 2)
                ForEach(list.prefix(4)) { s in
                    SessionRow(session: s, name: store.displayName(for: s),
                               state: store.state(of: s), label: MoodEngine.stateLabel(store, s)) { controller.tap(s) }
                }
            }
        }
    }
}

// MARK: - Permission card

/// "Claude wants to run a command": the command, and Allow / Deny.
/// Allow only becomes clickable after a moment, so a click meant for something else
/// (the notch opening right under the pointer) can't approve anything.
struct PermissionCard: View {
    var request: PermissionRequest
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: NotchController
    var project: String
    var more: Int

    static let armDelay: Double = 0.8

    var body: some View {
        let armed = Date().timeIntervalSince1970 - controller.permissionShownAt(request.id) >= Self.armDelay
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark.circle.fill").foregroundStyle(Palette.gold)
                Text("Claude wants to \(request.verb)")
                    .font(.system(size: 13, weight: .semibold))
                if !project.isEmpty {
                    Text(project)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if more > 0 {
                    Text("+\(more) waiting")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            if !request.summary.isEmpty {
                Text(request.summary)
                    .font(.system(size: 11.5, design: .monospaced))
                    .lineLimit(4)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.08)))
            }
            if !request.detail.isEmpty {
                Text(request.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                CardButton(title: "Deny", tint: Palette.red, filled: false) {
                    controller.answer(request, allow: false)
                }
                CardButton(title: "Answer in Terminal", tint: .white, filled: false) {
                    controller.answer(request, allow: nil)
                }
                Spacer(minLength: 0)
                CardButton(title: "Allow", tint: Palette.green, filled: true) {
                    controller.answer(request, allow: true)
                }
                .disabled(!armed)
                .opacity(armed ? 1 : 0.4)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.gold.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.gold.opacity(0.35), lineWidth: 1))
    }
}

/// A round icon button for the open notch (Settings, Jump to Claude).
struct RoundIconButton: View {
    var symbol: String
    var size: CGFloat
    var help: String
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white.opacity(hover ? 1 : 0.85))
                .frame(width: 30, height: 30)
                .background(Circle().fill(.white.opacity(hover ? 0.18 : 0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct CardButton: View {
    var title: String
    var tint: Color
    var filled: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(filled ? Color.black : tint)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(filled ? tint.opacity(hover ? 1 : 0.9) : tint.opacity(hover ? 0.18 : 0.1))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Building blocks

struct SessionRow: View {
    var session: Session
    var name: String
    var state: String
    var label: String
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle()
                    .fill(MoodEngine.color(state: state))
                    .frame(width: 6, height: 6)
                Text(name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(MoodEngine.shortDuration(Date().timeIntervalSince1970 - (session.state == "done" ? session.since : session.workStart)))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(hover ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// A small label over a value, optionally with a progress bar.
struct Chip: View {
    var label: String
    var value: String
    var pct: Double? = nil
    var gaugeWidth: CGFloat = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
            HStack(spacing: 6) {
                if let pct { GaugeBar(pct: pct, width: gaugeWidth) }
                Text(value)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .lineLimit(1)
            }
        }
    }
}

/// One step of Claude's plan: done, under way, or still to come.
struct StepRow: View {
    var step: TaskItem
    var current: Bool

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if step.done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green)
                } else if current {
                    Image(systemName: "circle.dotted").foregroundStyle(Palette.clay)
                } else {
                    Image(systemName: "circle").foregroundStyle(.white.opacity(0.35))
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 14)
            Text(step.subject.isEmpty ? "Step" : step.subject)
                .font(.system(size: 12, weight: current ? .semibold : .regular))
                .foregroundStyle(.white.opacity(step.done ? 0.5 : current ? 0.95 : 0.7))
                .strikethrough(false)
                .lineLimit(1)
        }
    }
}

/// A usage ring with the percentage in the middle and when it resets underneath.
struct RingChip: View {
    var label: String
    var pct: Double
    var reset: Double?

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                UsageRing(pct: pct, size: 26, line: 3.5)
                Text("\(Int((pct * 100).rounded()))")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                if let reset {
                    Text("↻ \(MoodEngine.resetIn(reset))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }
}

struct GaugeBar: View {
    var pct: Double
    var width: CGFloat
    var color: Color? = nil

    var body: some View {
        let p = min(1, max(0, pct))
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.18))
            Capsule().fill(color ?? Palette.gauge(p)).frame(width: max(3, width * p))
        }
        .frame(width: width, height: 5)
    }
}

/// Lays its children out in a row, wrapping onto the next line when they don't fit.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += rowH + 4; x = 0; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += rowH + 4; x = bounds.minX; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
