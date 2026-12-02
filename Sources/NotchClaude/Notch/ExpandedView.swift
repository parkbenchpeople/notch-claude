import SwiftUI

/// The open notch: big mascot, what Claude is doing, details, and other sessions.
struct ExpandedView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: NotchController

    static let width: CGFloat = 380

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { _ in
            VStack(alignment: .leading, spacing: 12) {
                header
                details
                sessionList
            }
            .frame(width: Self.width, alignment: .leading)
        }
        .foregroundStyle(.white)
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { controller.expandedSize = $0 }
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
            Button { controller.tap() } label: {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .help("Jump to Claude")
        }
        .contentShape(Rectangle())
        .onTapGesture { controller.tap() }
    }

    // MARK: Details

    @ViewBuilder private var details: some View {
        let info = store.details(for: store.focusSession?.id)
        let d = info.0
        let l = info.1
        if let d, d != SessionDetails() {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 18) {
                    if !d.model.isEmpty {
                        Chip(label: d.effort.isEmpty ? "MODEL" : "MODEL · \(d.effort.uppercased())", value: d.modelName)
                    }
                    if d.contextTokens > 0 {
                        if let limit = l?.contextLimit {
                            Chip(label: "CONTEXT",
                                 value: "\(compactTokens(d.contextTokens))/\(compactTokens(limit))",
                                 pct: Double(d.contextTokens) / Double(limit))
                        } else {
                            Chip(label: "CONTEXT", value: compactTokens(d.contextTokens))
                        }
                    }
                    if !d.project.isEmpty {
                        Chip(label: "PROJECT", value: d.project + (d.branch.isEmpty ? "" : " (\(d.branch))"))
                    }
                }
                if l?.fiveHour != nil || l?.week != nil {
                    HStack(alignment: .top, spacing: 18) {
                        if let used = l?.fiveHour, let reset = l?.fiveReset {
                            Chip(label: "5 HOURS ↻\(MoodEngine.resetIn(reset))", value: "\(Int(used.rounded()))%", pct: used / 100, gaugeWidth: 70)
                        }
                        if let used = l?.week, let reset = l?.weekReset {
                            Chip(label: "WEEK ↻\(MoodEngine.resetIn(reset))", value: "\(Int(used.rounded()))%", pct: used / 100, gaugeWidth: 70)
                        }
                    }
                }
            }
        } else if store.focusSession != nil {
            Text("No details for this session yet")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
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
                    SessionRow(session: s, project: store.projectName(for: s)) { controller.tap(s) }
                }
            }
        }
    }
}

struct SessionRow: View {
    var session: Session
    var project: String
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle()
                    .fill(MoodEngine.color(state: session.state))
                    .frame(width: 6, height: 6)
                Text(project)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(MoodEngine.stateLabel(session))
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

struct GaugeBar: View {
    var pct: Double
    var width: CGFloat

    var body: some View {
        let p = min(1, max(0, pct))
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.18))
            Capsule().fill(Palette.gauge(p)).frame(width: max(3, width * p))
        }
        .frame(width: width, height: 5)
    }
}
