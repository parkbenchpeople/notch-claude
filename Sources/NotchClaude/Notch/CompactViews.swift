import SwiftUI

/// Left of the notch: the mascot.
struct CompactLeadingView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var controller: NotchController

    var body: some View {
        let size = MascotView.size(height: 20)
        MascotView(store: store)
            .frame(width: size.width, height: size.height)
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
        HStack(spacing: 5) {
            switch mood {
            case .idle:
                Circle().fill(color.opacity(0.7)).frame(width: 6, height: 6)
            case .working:
                Image(systemName: MoodEngine.symbol(for: store.working.max(by: { $0.updated < $1.updated })?.tool ?? ""))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                Text(MoodEngine.compactText(store))
                    .foregroundStyle(.white.opacity(0.9))
            case .waiting:
                PulsingDot(color: color)
                Text(MoodEngine.compactText(store))
                    .foregroundStyle(color)
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(color)
                Text(MoodEngine.compactText(store))
                    .foregroundStyle(.white.opacity(0.9))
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
