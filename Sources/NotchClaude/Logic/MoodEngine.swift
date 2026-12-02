import Cocoa
import SwiftUI

/// Turns the session state into words, symbols and colours. Ported from touchbar-claude.
@MainActor
enum MoodEngine {
    static func scene(_ store: SessionStore) -> MascotScene {
        let t = CACurrentMediaTime() - store.animStart
        let now = Date().timeIntervalSince1970
        switch store.mood {
        case .idle:
            return MascotScene(mood: .idle, t: t, title: "Ready", subtitle: "Waiting for your prompt")
        case .waiting:
            let n = store.waiting.count
            return MascotScene(mood: .waiting, t: t, title: "Needs you",
                               subtitle: n > 1 ? "\(n) sessions are asking for permission" : "Claude is asking for permission")
        case .working:
            let dots = String(repeating: ".", count: Int(t * 2.5) % 4)
            let w = store.working.sorted { $0.updated > $1.updated }
            var sub: String
            if let s = w.first, !store.isPreview {
                sub = "\(label(for: s.tool)) · \(duration(now - s.workStart))"
                if w.count > 1 { sub += " · \(w.count) sessions" }
            } else {
                sub = "Editing files · \(duration(t))"
            }
            // A new spinner verb every few seconds, starting somewhere different each prompt.
            let seed = Int(store.working.first?.workStart ?? 0) % SpinnerVerbs.all.count
            let verb = SpinnerVerbs.all[(seed + Int(t / 3.2) * 11) % SpinnerVerbs.all.count]   // 11 is coprime with the count
            return MascotScene(mood: .working, t: t, title: verb + dots, subtitle: sub)
        case .done:
            var sub = "All finished"
            if let s = store.done.max(by: { $0.since < $1.since }), !store.isPreview, s.workStart > 0, s.since > s.workStart {
                sub = "Finished in \(duration(s.since - s.workStart))"
            }
            return MascotScene(mood: .done, t: t, title: "Done!", subtitle: sub)
        }
    }

    /// Short text for the right side of the compact notch.
    static func compactText(_ store: SessionStore) -> String {
        let now = Date().timeIntervalSince1970
        switch store.mood {
        case .idle: return ""
        case .waiting: return "You"
        case .working:
            if store.isPreview { return "0s" }
            guard let s = store.working.max(by: { $0.updated < $1.updated }) else { return "" }
            return shortDuration(now - s.workStart)
        case .done:
            guard !store.isPreview, let s = store.done.max(by: { $0.since < $1.since }), s.since > s.workStart, s.workStart > 0 else { return "Done" }
            return shortDuration(s.since - s.workStart)
        }
    }

    static func label(for tool: String) -> String {
        switch tool {
        case "": return "Thinking"
        case "Bash", "BashOutput", "KillShell": return "Running a command"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "Editing files"
        case "Read": return "Reading files"
        case "Grep", "Glob", "LS": return "Searching the code"
        case "WebFetch", "WebSearch": return "Browsing the web"
        case "Task", "Agent": return "Running a subagent"
        case "TodoWrite": return "Planning"
        default: return tool.hasPrefix("mcp__") ? "Using a tool" : tool
        }
    }

    /// SF Symbol for what a working session is doing right now.
    static func symbol(for tool: String) -> String {
        switch tool {
        case "": return "sparkles"
        case "Bash", "BashOutput", "KillShell": return "terminal"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "pencil"
        case "Read": return "doc.text"
        case "Grep", "Glob", "LS": return "magnifyingglass"
        case "WebFetch", "WebSearch": return "globe"
        case "Task", "Agent": return "person.2"
        case "TodoWrite": return "checklist"
        default: return "wrench.and.screwdriver"
        }
    }

    static func stateLabel(_ s: Session) -> String {
        switch s.state {
        case "waiting": return "Needs you"
        case "working": return label(for: s.tool)
        case "done": return "Done"
        default: return "Ready"
        }
    }

    static func color(_ mood: Mood) -> Color {
        switch mood {
        case .idle: return Palette.idle
        case .working: return Palette.clay
        case .waiting: return Palette.gold
        case .done: return Palette.green
        }
    }

    static func color(state: String) -> Color {
        color(Mood(rawValue: state) ?? .idle)
    }

    static func duration(_ s: Double) -> String {
        let s = Int(max(0, s))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \(s % 3600 / 60)m"
    }

    static func shortDuration(_ s: Double) -> String {
        let s = Int(max(0, s))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600)h\(s % 3600 / 60)m"
    }

    static func resetIn(_ epoch: Double) -> String {
        let m = Int(max(0, epoch - Date().timeIntervalSince1970) / 60)
        if m >= 24 * 60 { return "\(m / 1440)d\(m % 1440 / 60)h" }
        return m >= 60 ? "\(m / 60)h\(m % 60)m" : "\(m)m"
    }
}

/// The playful words Claude Code shows while it works.
enum SpinnerVerbs {
    static let all = [
        "Forging", "Herding", "Stewing", "Brewing", "Ideating", "Crafting", "Honking",
        "Hustling", "Whirring", "Thinking", "Clauding", "Doodling", "Noodling", "Hatching",
        "Finagling", "Churning", "Shucking", "Puttering", "Tinkering", "Moseying", "Conjuring",
        "Mustering", "Wrangling", "Pondering", "Crunching", "Cogitating", "Marinating", "Simmering",
    ]
}

/// Same colours as the mascot's palette.
enum Palette {
    static let clay = Color(red: 217.0 / 255, green: 119.0 / 255, blue: 87.0 / 255)    // #D97757
    static let gold = Color(red: 242.0 / 255, green: 193.0 / 255, blue: 78.0 / 255)    // #F2C14E
    static let green = Color(red: 139.0 / 255, green: 209.0 / 255, blue: 124.0 / 255)  // #8BD17C
    static let idle = Color(white: 0.55)

    static func gauge(_ p: Double) -> Color {
        p < 0.6 ? Color(red: 0.55, green: 0.82, blue: 0.49)
            : p < 0.85 ? Color(red: 0.95, green: 0.76, blue: 0.31)
            : Color(red: 0.91, green: 0.40, blue: 0.36)
    }
}
