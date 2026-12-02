import SwiftUI

/// Left of the notch: the mascot, with up to five helper mascots for subagents.
struct CompactLeadingView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: NotchController

    static let maxHelpers = 5

    var body: some View {
        let size = MascotView.size(height: 20)
        let helpers = store.prefs.subagents ? store.subagents : []
        HStack(spacing: 1) {
            MascotView(store: store)
                .frame(width: size.width, height: size.height)
            if !helpers.isEmpty {
                HStack(spacing: -2) {
                    ForEach(helpers.prefix(Self.maxHelpers)) { h in
                        HelperMascotView(helper: h)
                            .frame(width: 15, height: 10)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .offset(y: 4)   // standing next to Claude, feet on the same line
                if helpers.count > Self.maxHelpers {
                    Text("+\(helpers.count - Self.maxHelpers)")
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: helpers.map(\.id))
        .scaleEffect(controller.isHovering ? 1.1 : 1, anchor: .center)
        .offset(y: controller.gestureNudge)
        .contentShape(Rectangle())
        .onTapGesture { controller.tap() }
        .help("Click to jump to Claude")
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { controller.leadingWidth = $0 }
    }
}

/// Right of the notch: what's going on, in a word or two.
struct CompactTrailingView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: NotchController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            content
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .frame(height: 20)
        .scaleEffect(controller.isHovering ? 1.06 : 1, anchor: .center)
        .contentShape(Rectangle())
        .onTapGesture { controller.tap() }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { controller.trailingWidth = $0 }
    }

    @ViewBuilder private var content: some View {
        let mood = store.mood
        let color = MoodEngine.color(mood)
        let count = store.active.count
        let text = MoodEngine.compactText(store)
        HStack(spacing: 5) {
            if store.prefs.compactRing, let used = store.usage?.fiveHour {
                UsageRing(pct: used / 100, size: 13, line: 2.5)
            }
            switch mood {
            case .idle:
                Circle().fill(color.opacity(0.7)).frame(width: 6, height: 6)
            case .waiting:
                PulsingDot(color: color)
                Text(text).foregroundStyle(color)
            default:
                if let symbol = MoodEngine.compactSymbol(store) {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(color)
                }
                if !text.isEmpty {
                    Text(text).foregroundStyle(mood == .failed ? color : Color.white.opacity(0.9))
                }
            }
            if count > 1 {
                Text("×\(count)")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .animation(.smooth(duration: 0.25), value: mood)
    }
}

/// The "Needs you" dot: breathes so it catches your eye without flashing.
struct PulsingDot: View {
    var color: Color
    var size: CGFloat = 7
    @State private var on = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(on ? 1.25 : 0.8)
            .opacity(on ? 1 : 0.55)
            .onAppear {
                guard !Motion.reduce else { on = true; return }
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

/// A usage ring like the ones in Claude Code: a track with the used part filled in.
struct UsageRing: View {
    var pct: Double
    var size: CGFloat
    var line: CGFloat

    var body: some View {
        let p = min(1, max(0, pct))
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: line)
            Circle()
                .trim(from: 0, to: max(0.02, p))
                .stroke(Palette.gauge(p), style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .padding(line / 2)
    }
}
