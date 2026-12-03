import Cocoa
import SwiftUI

/// Turns the session state into words, symbols and colours. Based on touchbar-claude.
@MainActor
enum MoodEngine {
    static func scene(_ store: SessionStore) -> MascotScene {
        let t = CACurrentMediaTime() - store.animStart
        let now = Date().timeIntervalSince1970
        var sc: MascotScene
        switch store.mood {
        case .idle:
            sc = MascotScene(mood: .idle, t: t, title: "Ready", subtitle: "Waiting for your prompt")

        case .waiting:
            if let r = store.permissions.first {
                sc = MascotScene(mood: .waiting, t: t, title: "Needs you", subtitle: "Wants to \(r.verb)")
            } else {
                let n = store.waiting.count
                sc = MascotScene(mood: .waiting, t: t, title: "Needs you",
                                 subtitle: n > 1 ? "\(n) sessions are waiting for you" : "Claude is waiting for you")
            }

        case .working:
            let dots = String(repeating: ".", count: Int(t * 2.5) % 4)
            let w = store.working.sorted { $0.updated > $1.updated }
            var sub: String
            if let s = w.first, !store.isPreview {
                let x = store.extras[s.id]
                if let c = x?.compactingSince, now - c < 300 {
                    sub = "Compacting the conversation"
                } else if store.recentToolFailure {
                    sub = "Hit an error, trying again"
                } else if let task = x?.currentTask, !task.subject.isEmpty {
                    sub = task.subject
                } else {
                    sub = "\(label(for: s.tool)) · \(duration(now - s.workStart))"
                }
                if w.count > 1 { sub += " · \(w.count) sessions" }
            } else {
                sub = "Editing files · \(duration(t))"
            }
            // A new spinner verb every few seconds, starting somewhere different each prompt.
            let seed = Int(store.working.first?.workStart ?? 0) % SpinnerVerbs.all.count
            let verb = SpinnerVerbs.all[(seed + Int(t / 3.2) * 11) % SpinnerVerbs.all.count]   // 11 is coprime with the count
            sc = MascotScene(mood: .working, t: t, title: verb + dots, subtitle: sub)
            sc.alert = store.recentToolFailure && !store.isPreview

        case .done:
            var sub = "All finished"
            if let s = store.done.max(by: { $0.since < $1.since }), !store.isPreview, s.workStart > 0, s.since > s.workStart {
                sub = "Finished in \(duration(s.since - s.workStart))"
            }
            sc = MascotScene(mood: .done, t: t, title: "Done!", subtitle: sub)

        case .failed:
            let f = store.sessions(in: "failed").compactMap { store.extras[$0.id]?.failure }.max { $0.at < $1.at }
            sc = MascotScene(mood: .failed, t: t, title: "Something went wrong",
                             subtitle: store.isPreview ? "Claude's servers had a hiccup" : errorText(f?.error ?? "unknown"))

        case .limited:
            sc = MascotScene(mood: .limited, t: t, title: "Out of tokens", subtitle: limitText(store))
        }
        sc.sweat = store.previewSweat || (store.isSweating && !store.isPreview)
        return sc
    }

    static func limitText(_ store: SessionStore) -> String {
        if store.isPreview { return "Back in 1h 12m" }
        guard let r = store.limitReset else { return "Waiting for your limit to reset" }
        return "Back in \(duration(r - Date().timeIntervalSince1970, seconds: false)) (\(clock(r)))"
    }

    static func errorText(_ e: String) -> String {
        switch e {
        case "rate_limit": return "You hit your usage limit"
        case "server_error": return "Claude's servers had a hiccup"
        case "authentication_failed": return "Signed out: log in again"
        case "oauth_org_not_allowed": return "Your organisation doesn't allow this"
        case "account_on_hold": return "Your account is on hold"
        case "billing_error": return "There's a billing problem"
        case "invalid_request": return "Claude rejected the request"
        case "model_not_found": return "That model isn't available"
        case "max_output_tokens": return "The answer got too long"
        case "cloud_credential_error": return "Cloud credentials don't work"
        default: return "Claude stopped with an error"
        }
    }

    /// Text for the right side of the compact notch.
    static func compactText(_ store: SessionStore) -> String {
        let now = Date().timeIntervalSince1970
        switch store.mood {
        case .idle: return ""
        case .waiting: return store.permissions.isEmpty ? "You" : "Allow?"
        case .failed: return "Error"
        case .limited:
            if store.isPreview { return "1h12m" }
            guard let r = store.limitReset else { return "Limit" }
            return shortDuration(r - now)
        case .working:
            if store.isPreview { return "0s" }
            guard let s = store.working.max(by: { $0.updated < $1.updated }) else { return "" }
            if store.prefs.taskProgress, let x = store.extras[s.id], !x.tasks.isEmpty {
                return "\(x.taskDone)/\(x.tasks.count)"
            }
            return shortDuration(now - s.workStart)
        case .done:
            guard !store.isPreview, let s = store.done.max(by: { $0.since < $1.since }), s.since > s.workStart, s.workStart > 0 else { return "Done" }
            return shortDuration(s.since - s.workStart)
        }
    }

    /// SF Symbol shown before the compact text.
    static func compactSymbol(_ store: SessionStore) -> String? {
        switch store.mood {
        case .idle, .waiting: return nil
        case .failed: return "exclamationmark.triangle.fill"
        case .limited: return "moon.zzz.fill"
        case .done: return "checkmark"
        case .working:
            if let s = store.working.max(by: { $0.updated < $1.updated }),
               store.prefs.taskProgress, let x = store.extras[s.id], !x.tasks.isEmpty { return "checklist" }
            return symbol(for: store.working.max(by: { $0.updated < $1.updated })?.tool ?? "")
        }
    }

    static func label(for tool: String) -> String {
        switch tool {
        case "": return "Thinking"
        case "chat": return "Writing an answer"
        case "Bash", "BashOutput", "KillShell": return "Running a command"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "Editing files"
        case "Read": return "Reading files"
        case "Grep", "Glob", "LS": return "Searching the code"
        case "WebFetch", "WebSearch": return "Browsing the web"
        case "Task", "Agent": return "Running a subagent"
        case "TodoWrite", "TaskCreate", "TaskUpdate": return "Planning"
        default:
            if tool.hasSuffix("update_plan") { return "Planning" }
            if tool.hasSuffix("wrap_up") { return "Wrapping up" }
            return tool.hasPrefix("mcp__") ? "Using a tool" : tool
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
        case "TodoWrite", "TaskCreate", "TaskUpdate": return "checklist"
        default: return tool.hasSuffix("update_plan") ? "checklist" : "wrench.and.screwdriver"
        }
    }

    static func stateLabel(_ store: SessionStore, _ s: Session) -> String {
        switch store.state(of: s) {
        case "waiting": return "Needs you"
        case "working": return label(for: s.tool)
        case "done": return "Done"
        case "failed": return "Error"
        case "limited": return "Out of tokens"
        default: return "Ready"
        }
    }

    static func color(_ mood: Mood) -> Color {
        switch mood {
        case .idle: return Palette.idle
        case .working: return Palette.clay
        case .waiting: return Palette.gold
        case .done: return Palette.green
        case .failed: return Palette.red
        case .limited: return Palette.moon
        }
    }

    static func color(state: String) -> Color {
        color(Mood(rawValue: state) ?? .idle)
    }

    static func duration(_ s: Double, seconds: Bool = true) -> String {
        let s = Int(max(0, s))
        if s < 60 { return seconds ? "\(s)s" : "under a minute" }
        if s < 3600 { return seconds ? "\(s / 60)m \(s % 60)s" : "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h \(s % 3600 / 60)m" }
        return "\(s / 86400)d \(s % 86400 / 3600)h"
    }

    static func shortDuration(_ s: Double) -> String {
        let s = Int(max(0, s))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h\(s % 3600 / 60)m" }
        return "\(s / 86400)d\(s % 86400 / 3600)h"
    }

    static func resetIn(_ epoch: Double) -> String {
        let m = Int(max(0, epoch - Date().timeIntervalSince1970) / 60)
        if m >= 24 * 60 { return "\(m / 1440)d\(m % 1440 / 60)h" }
        return m >= 60 ? "\(m / 60)h\(m % 60)m" : "\(m)m"
    }

    /// "14:05", or "Fri 09:00" when it's not today.
    static func clock(_ epoch: Double) -> String {
        let d = Date(timeIntervalSince1970: epoch)
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "EEE HH:mm"
        return f.string(from: d)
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
    static let red = Color(red: 232.0 / 255, green: 102.0 / 255, blue: 92.0 / 255)     // #E8665C
    static let moon = Color(red: 185.0 / 255, green: 198.0 / 255, blue: 255.0 / 255)   // #B9C6FF
    static let idle = Color(white: 0.55)

    /// Colours for the helper (subagent) mascots, in the order they start.
    static let helpers: [CGColor] = [
        CGColor(srgbRed: 0x6F / 255.0, green: 0xB7 / 255.0, blue: 0xE8 / 255.0, alpha: 1),   // blue
        CGColor(srgbRed: 0x8B / 255.0, green: 0xD1 / 255.0, blue: 0x7C / 255.0, alpha: 1),   // green
        CGColor(srgbRed: 0xE8 / 255.0, green: 0x6F / 255.0, blue: 0xA8 / 255.0, alpha: 1),   // pink
        CGColor(srgbRed: 0xF2 / 255.0, green: 0xC1 / 255.0, blue: 0x4E / 255.0, alpha: 1),   // gold
        CGColor(srgbRed: 0xA7 / 255.0, green: 0x8B / 255.0, blue: 0xFA / 255.0, alpha: 1),   // purple
    ]

    static func helper(_ i: Int) -> CGColor { helpers[((i % helpers.count) + helpers.count) % helpers.count] }

    static func gauge(_ p: Double) -> Color {
        p < 0.6 ? Color(red: 0.55, green: 0.82, blue: 0.49)
            : p < 0.85 ? Color(red: 0.95, green: 0.76, blue: 0.31)
            : Color(red: 0.91, green: 0.40, blue: 0.36)
    }
}
