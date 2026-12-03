import Foundation

/// A subagent Claude started, shown as a small coloured mascot.
struct Subagent: Identifiable, Equatable {
    let id: String
    let type: String          // e.g. "Explore"
    let started: Double
    let colorIndex: Int
}

struct TaskItem: Equatable {
    let id: String
    var subject: String
    var done: Bool
    var active = false        // being worked on right now (older to-do list only)
}

/// A turn that ended because of an API error (StopFailure).
struct Failure: Equatable {
    let error: String         // rate_limit, server_error, authentication_failed, ...
    let detail: String
    let at: Double
}

/// What we learn about a session from the extra hook events.
struct SessionExtras: Equatable {
    var subagents: [Subagent] = []
    var tasks: [TaskItem] = []
    var failure: Failure?
    var toolFailureAt: Double?
    var compactingSince: Double?
    var nextColor = 0
    var folder = ""           // the folder Claude works in, as a last-resort name


    var taskDone: Int { tasks.filter(\.done).count }
    var currentTask: TaskItem? { tasks.first { $0.active && !$0.done } ?? tasks.first { !$0.done } }

    mutating func apply(_ name: String, _ o: [String: Any], at: Double) {
        if let cwd = o["cwd"] as? String, !cwd.isEmpty { folder = (cwd as NSString).lastPathComponent }
        switch name {
        case "SessionStart":
            failure = nil
            compactingSince = nil
            subagents = []
        case "UserPromptSubmit":
            failure = nil
            toolFailureAt = nil
            compactingSince = nil
            if !tasks.isEmpty && tasks.allSatisfy(\.done) { tasks = [] }   // a fresh list for new work
        case "Stop":
            subagents = []
            compactingSince = nil
        case "StopFailure":
            let detail = (o["last_assistant_message"] as? String) ?? (o["error_details"] as? String) ?? ""
            failure = Failure(error: o["error"] as? String ?? "unknown", detail: detail, at: at)
            subagents = []
            compactingSince = nil
        case "PostToolUseFailure":
            if (o["is_interrupt"] as? Bool) != true { toolFailureAt = at }
        case "SubagentStart":
            let id = o["agent_id"] as? String ?? UUID().uuidString
            guard !subagents.contains(where: { $0.id == id }) else { return }
            subagents.append(Subagent(id: id, type: o["agent_type"] as? String ?? "Helper", started: at, colorIndex: nextColor))
            nextColor += 1
        case "SubagentStop":
            if let id = o["agent_id"] as? String {
                subagents.removeAll { $0.id == id }
            } else if !subagents.isEmpty {
                subagents.removeFirst()
            }
        case "TaskCreated", "TaskCompleted":
            let id = o["task_id"] as? String ?? UUID().uuidString
            let subject = o["task_subject"] as? String ?? ""
            let done = name == "TaskCompleted"
            if !done, !tasks.isEmpty, tasks.allSatisfy(\.done) { tasks = [] }
            if let i = tasks.firstIndex(where: { $0.id == id }) {
                if !subject.isEmpty { tasks[i].subject = subject }
                if done { tasks[i].done = true }
            } else {
                tasks.append(TaskItem(id: id, subject: subject, done: done))
            }
        case "PreToolUse":
            // A plan sent whole each time it changes: Claude Code's to-do list (TodoWrite), or the
            // Claude app's plan (a tool named …update_plan). Each step: its words and its status.
            let tool = o["tool_name"] as? String ?? ""
            guard tool == "TodoWrite" || tool.hasSuffix("update_plan"),
                  let input = o["tool_input"] as? [String: Any], let steps = Self.planSteps(input), !steps.isEmpty else { return }
            tasks = steps.enumerated().map { i, t in
                let status = ((t["status"] as? String) ?? (t["state"] as? String) ?? "").lowercased()
                let done = ["completed", "complete", "done", "finished"].contains(status) || (t["done"] as? Bool) == true || (t["completed"] as? Bool) == true
                let active = !done && ["in_progress", "in-progress", "active", "running", "doing", "current"].contains(status)
                return TaskItem(id: "plan-\(i)", subject: Self.stepText(t, active: active), done: done, active: active)
            }
        case "PreCompact":
            compactingSince = at
        case "PostCompact":
            compactingSince = nil
        default:
            break
        }
        // A subagent that never reported back (Claude was stopped) shouldn't hang around forever.
        subagents.removeAll { at - $0.started > 30 * 60 }
    }
}

extension SessionExtras {
    /// The list of steps in a plan tool's input, whatever its key is called.
    static func planSteps(_ input: [String: Any]) -> [[String: Any]]? {
        for key in ["todos", "plan", "steps", "items", "tasks"] {
            if let a = input[key] as? [[String: Any]] { return a }
        }
        return input.values.compactMap { $0 as? [[String: Any]] }.first
    }

    /// A step's words: what it's doing now while it's under way, else its name.
    static func stepText(_ t: [String: Any], active: Bool) -> String {
        if active, let a = t["activeForm"] as? String, !a.isEmpty { return a }
        for key in ["content", "title", "step", "text", "name", "subject", "description", "label"] {
            if let s = t[key] as? String, !s.isEmpty { return s }
        }
        return ""
    }
}

/// A permission question waiting for an answer in the notch (written by notchclaude-permission.sh).
struct PermissionRequest: Identifiable, Equatable {
    let id: String            // "<time>-<pid of the waiting hook>"
    let sessionId: String
    let tool: String
    let summary: String       // the command, file or address it's about
    let detail: String        // Claude's own description, when it gave one
    let pid: pid_t
    let created: Double

    /// "Run a command", "Edit a file", ...
    var verb: String {
        switch tool {
        case "Bash": return "run a command"
        case "Edit", "MultiEdit": return "edit a file"
        case "Write": return "write a file"
        case "NotebookEdit": return "edit a notebook"
        case "Read": return "read a file"
        case "WebFetch": return "open a web page"
        case "WebSearch": return "search the web"
        default:
            if tool.hasPrefix("mcp__") {
                let parts = tool.split(separator: "_", omittingEmptySubsequences: true)
                return "use \(parts.count > 1 ? String(parts[1]) : "a tool")"
            }
            return "use \(tool)"
        }
    }

    static func parse(id: String, json o: [String: Any], created: Double) -> PermissionRequest? {
        guard let pidText = id.split(separator: "-").last, let pid = pid_t(pidText) else { return nil }
        let tool = o["tool_name"] as? String ?? "a tool"
        let input = o["tool_input"] as? [String: Any] ?? [:]
        var summary = ""
        for key in ["command", "file_path", "notebook_path", "url", "query", "path", "pattern"] {
            if let v = input[key] as? String, !v.isEmpty { summary = v; break }
        }
        if summary.isEmpty, let first = input.values.compactMap({ $0 as? String }).first { summary = first }
        let sid = SessionStore.cleanId(o["session_id"] as? String ?? "default")
        return PermissionRequest(id: id, sessionId: sid, tool: tool, summary: summary,
                                 detail: input["description"] as? String ?? "", pid: pid, created: created)
    }
}

/// Plan usage for the account, from the most recent status line Claude Code wrote.
struct AccountUsage: Equatable {
    var fiveHour: Double?, fiveReset: Double?
    var week: Double?, weekReset: Double?
    var savedAt: Double

    /// When the usage limit you've hit resets, if you've hit one.
    var limitReset: Double? {
        let now = Date().timeIntervalSince1970
        var r: Double?
        if let u = fiveHour, u >= 100, let t = fiveReset, t > now { r = t }
        if let u = week, u >= 100, let t = weekReset, t > now { r = max(r ?? 0, t) }
        return r
    }
}

/// Extra facts per session from its status line file: its name, cost, lines changed, pull request.
struct StatusInfo: Equatable {
    var sessionName = ""
    var cost: Double?
    var linesAdded = 0, linesRemoved = 0
    var prNumber: Int?
    var prState = ""
    var prURL: URL?

    static func read(_ url: URL) -> StatusInfo? {
        guard let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var s = StatusInfo()
        s.sessionName = o["session_name"] as? String ?? ""
        if let c = o["cost"] as? [String: Any] {
            s.cost = (c["total_cost_usd"] as? NSNumber)?.doubleValue
            s.linesAdded = (c["total_lines_added"] as? NSNumber)?.intValue ?? 0
            s.linesRemoved = (c["total_lines_removed"] as? NSNumber)?.intValue ?? 0
        }
        if let pr = o["pr"] as? [String: Any] {
            s.prNumber = (pr["number"] as? NSNumber)?.intValue
            s.prState = pr["review_state"] as? String ?? ""
            s.prURL = (pr["url"] as? String).flatMap(URL.init(string:))
        }
        return s
    }
}
