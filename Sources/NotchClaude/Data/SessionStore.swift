import Cocoa
import Combine

/// One Claude Code session, as written by claudebar-hook.sh to
/// ~/.claude/claudebar/sessions/<id> as "state since workStart updated tool".
struct Session: Identifiable, Equatable {
    var id: String
    var state: String
    var since: Double
    var workStart: Double
    var updated: Double
    var tool: String
}

/// Watches the files the Claude Code hooks write and works out what the mascot should be doing.
@MainActor
final class SessionStore: ObservableObject {
    static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claudebar")
    static let dir = root.appendingPathComponent("sessions")
    static let metaDir = root.appendingPathComponent("meta")
    static let statusDir = root.appendingPathComponent("status")
    static let eventsDir = root.appendingPathComponent("events")
    static let permissionsDir = root.appendingPathComponent("permissions")
    static let pidsDir = root.appendingPathComponent("pids")
    static let notchDir = root.appendingPathComponent("notch")

    static let doneHold: Double = 60             // celebrate this long, then go back to Ready
    static let staleWorking: Double = 20 * 60    // a "working" session that went quiet this long has died
    static let failureHold: Double = 15 * 60     // an error stays on screen this long unless you carry on

    let prefs: Preferences

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var extras: [String: SessionExtras] = [:]
    @Published private(set) var permissions: [PermissionRequest] = []
    @Published private(set) var usage: AccountUsage?
    @Published private(set) var mood: Mood = .idle
    @Published private(set) var animStart = CACurrentMediaTime()
    /// Claude is open: the desktop app runs, or a Claude Code session is open somewhere.
    @Published private(set) var claudeOpen = false

    /// Regular chats in the Claude app, followed through its Stop and Send buttons.
    let chats: ChatWatcher
    static let chatId = "claude-chat"
    private var chatSession: Session?

    private var preview: (mood: Mood, until: Double)?
    var isPreview: Bool { preview != nil }
    /// The Sweat preview: Building, with sweat.
    private(set) var previewSweat = false

    private var sources: [DispatchSourceFileSystemObject] = []
    private var timer: Timer?
    private var heartbeat: Timer?
    private let reader = TranscriptReader()
    private var detailCache: [String: (at: Double, details: SessionDetails?, limits: Limits?, status: StatusInfo?)] = [:]
    private var answered = Set<String>()

    init(prefs: Preferences) {
        self.prefs = prefs
        self.chats = ChatWatcher(prefs: prefs)
    }

    // MARK: Watching

    func start() {
        let fm = FileManager.default
        for d in [Self.dir, Self.eventsDir, Self.permissionsDir, Self.notchDir] {
            try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        watch()
        chats.onChange = { [weak self] in self?.refresh() }
        chats.start()
        // Time changes the mood too (Done goes back to Ready after a minute), so look again
        // every couple of seconds even when no file changed. This also re-arms the watchers.
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.sources.isEmpty { self.watch() }
                self.refresh()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        settingsChanged()
        refresh()
    }

    /// The hooks write "<name>.tmp" and rename it, so every update is a change to a folder itself.
    private func watch() {
        for s in sources { s.cancel() }
        sources = []
        for d in [Self.dir, Self.eventsDir, Self.permissionsDir] {
            let fd = open(d.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if !src.data.intersection([.delete, .rename]).isEmpty {
                        // The folder itself went away (uninstall, or a clean-up): watch again later.
                        for s in self.sources { s.cancel() }
                        self.sources = []
                    }
                    self.refresh()
                }
            }
            src.setCancelHandler { close(fd) }
            src.resume()
            sources.append(src)
        }
    }

    /// Settings changed: tell the permission hook whether to wait for the notch, and for how long.
    func settingsChanged() {
        heartbeat?.invalidate()
        heartbeat = nil
        let hb = Self.notchDir.appendingPathComponent("heartbeat")
        guard prefs.permissionButtons else {
            try? FileManager.default.removeItem(at: hb)
            return
        }
        try? "\(prefs.permissionWait)".write(to: Self.notchDir.appendingPathComponent("permission-wait"), atomically: true, encoding: .utf8)
        Self.beat(hb)
        let t = Timer(timeInterval: 2, repeats: true) { _ in SessionStore.beat(hb) }
        RunLoop.main.add(t, forMode: .common)
        heartbeat = t
    }

    /// "Still here": the permission hook only waits for the notch while this file is fresh.
    nonisolated private static func beat(_ url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "\(Int(Date().timeIntervalSince1970))".write(to: url, atomically: true, encoding: .utf8)
    }

    /// The app is quitting: the permission hook must stop waiting for us.
    func stop() {
        heartbeat?.invalidate()
        try? FileManager.default.removeItem(at: Self.notchDir.appendingPathComponent("heartbeat"))
        for r in permissions { write(answer: "terminal", for: r) }
    }

    func refresh() {
        var list = Self.readSessions()
        updateChat(hookSessions: list)
        if let c = chatSession { list.append(c) }
        if list != sessions { sessions = list }

        var x = extras
        drainEvents(into: &x)
        x = x.filter { k, _ in list.contains { $0.id == k } }   // forget sessions that ended
        if x != extras { extras = x }

        let p = readPermissions()
        if p != permissions { permissions = p }

        let open = !list.isEmpty || chats.appRunning
        if open != claudeOpen { claudeOpen = open }

        let u = Self.readUsage()
        if u != usage { usage = u }

        var m = computeMood()
        if let pv = preview {
            if CACurrentMediaTime() < pv.until { m = pv.mood } else { preview = nil; previewSweat = false }
        }
        setMood(m)
    }

    func startPreview(_ m: Mood, sweat: Bool = false) {
        previewSweat = sweat
        preview = (m, CACurrentMediaTime() + (m == .done ? 20 : 12))
        mood = m                        // set directly so the animation restarts even for the same mood
        animStart = CACurrentMediaTime()
    }

    private func setMood(_ m: Mood) {
        guard m != mood else { return }
        mood = m
        animStart = CACurrentMediaTime()
    }

    // MARK: Regular chats

    /// Turns what the chat watcher sees into a session of its own: working while
    /// Claude writes, done for a minute after, then gone.
    private func updateChat(hookSessions: [Session]) {
        let now = Date().timeIntervalSince1970
        // A Claude Code session in the Claude app shows the same Stop button. Don't count it twice.
        let codeInApp = hookSessions.contains { s in
            s.state == "working" && meta(s.id).dropFirst(2).first == ChatWatcher.bundleId
        }
        if chats.phase == .writing && !codeInApp {
            if var c = chatSession, c.state == "working" {
                c.updated = now
                chatSession = c
            } else {
                chatSession = Session(id: Self.chatId, state: "working", since: now, workStart: now, updated: now, tool: "chat")
            }
            return
        }
        guard var c = chatSession else { return }
        if c.state == "working" {
            if chats.phase == .none && !chats.appRunning { chatSession = nil; return }   // app closed mid-answer
            c.state = "done"
            c.since = now
            c.updated = now
            chatSession = c
        } else if now - c.since > Self.doneHold || !chats.appRunning {
            chatSession = nil
        }
    }

    // MARK: Reading files

    private static func readSessions() -> [Session] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        let now = Date().timeIntervalSince1970
        var out: [Session] = []
        for f in files where !f.hasPrefix(".") && !f.hasSuffix(".tmp") {
            let url = dir.appendingPathComponent(f)
            guard let s = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let parts = s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ", maxSplits: 4).map(String.init)
            guard parts.count >= 4, let since = Double(parts[1]), let ws = Double(parts[2]), let up = Double(parts[3]) else { continue }
            if now - up > 12 * 3600 || !isAlive(f) {   // abandoned, or its Claude process is gone
                try? fm.removeItem(at: url)
                try? fm.removeItem(at: pidsDir.appendingPathComponent(f))
                continue
            }
            out.append(Session(id: f, state: parts[0], since: since, workStart: ws, updated: up, tool: parts.count > 4 ? parts[4] : ""))
        }
        return out.sorted { $0.id < $1.id }
    }

    /// The event hook records the Claude process of each session. No record: assume it's alive.
    private static func isAlive(_ sid: String) -> Bool {
        guard let text = try? String(contentsOf: pidsDir.appendingPathComponent(sid), encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1 else { return true }
        return kill(pid, 0) == 0 || errno != ESRCH
    }

    private func drainEvents(into x: inout [String: SessionExtras]) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Self.eventsDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        var items: [(at: Double, name: String, json: [String: Any])] = []
        for url in files where url.pathExtension == "json" {
            let at = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970
                ?? Date().timeIntervalSince1970
            if let data = try? Data(contentsOf: url),
               let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                items.append((at, url.lastPathComponent, o))
            }
            try? fm.removeItem(at: url)
        }
        items.sort { $0.at == $1.at ? $0.name < $1.name : $0.at < $1.at }
        for item in items {
            guard let name = item.json["hook_event_name"] as? String else { continue }
            let sid = Self.cleanId(item.json["session_id"] as? String ?? "default")
            if name == "SessionEnd" { x[sid] = nil; continue }
            var e = x[sid] ?? SessionExtras()
            e.apply(name, item.json, at: item.at)
            x[sid] = e
        }
    }

    private func readPermissions() -> [PermissionRequest] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Self.permissionsDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        var out: [PermissionRequest] = []
        for url in files where url.pathExtension == "json" {
            let id = url.deletingPathExtension().lastPathComponent
            guard !answered.contains(id),
                  !fm.fileExists(atPath: Self.permissionsDir.appendingPathComponent(id + ".answer").path) else { continue }
            let created = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970
                ?? Date().timeIntervalSince1970
            guard let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let r = PermissionRequest.parse(id: id, json: o, created: created) else { continue }
            // The hook gave up or was stopped: nothing is waiting any more.
            if kill(r.pid, 0) != 0 && errno == ESRCH {
                try? fm.removeItem(at: url)
                continue
            }
            // Answered in the terminal: the session has moved on since it asked.
            if let s = sessions.first(where: { $0.id == r.sessionId }), s.state != "waiting", s.updated > r.created + 1 {
                write(answer: "terminal", for: r)
                continue
            }
            out.append(r)
        }
        return out.sorted { $0.created < $1.created }
    }

    private static func readUsage() -> AccountUsage? {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: statusDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        let now = Date().timeIntervalSince1970
        var newest: (Double, URL)?
        for url in files where url.pathExtension == "json" {
            let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
            if now - m > 7 * 86400 { try? fm.removeItem(at: url); continue }   // tidy up old sessions
            if m > (newest?.0 ?? 0) { newest = (m, url) }
        }
        guard let (saved, url) = newest, let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rl = o["rate_limits"] as? [String: Any] else { return nil }
        var u = AccountUsage(savedAt: saved)
        func window(_ key: String) -> (Double, Double)? {
            guard let w = rl[key] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue,
                  let reset = (w["resets_at"] as? NSNumber)?.doubleValue, reset > now else { return nil }
            return (used, reset)
        }
        if let (used, reset) = window("five_hour") { u.fiveHour = used; u.fiveReset = reset }
        if let (used, reset) = window("seven_day") { u.week = used; u.weekReset = reset }
        return (u.fiveHour == nil && u.week == nil) ? nil : u
    }

    /// Same clean-up the hooks do on session ids (tr -cd 'A-Za-z0-9_-').
    nonisolated static func cleanId(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars where (u.isASCII && CharacterSet.alphanumerics.contains(u)) || u == "_" || u == "-" {
            out.unicodeScalars.append(u)
        }
        return out.isEmpty ? "default" : out
    }

    // MARK: Permissions

    func answer(_ r: PermissionRequest, allow: Bool?) {
        write(answer: allow == true ? "allow" : allow == false ? "deny" : "terminal", for: r)
        permissions.removeAll { $0.id == r.id }
        refresh()
    }

    private func write(answer: String, for r: PermissionRequest) {
        answered.insert(r.id)
        let url = Self.permissionsDir.appendingPathComponent(r.id + ".answer")
        try? answer.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: States and mood

    /// What a session is doing, including the states only Notch Claude knows about:
    /// waiting, limited (out of tokens), failed (error), working, done or idle.
    func state(of s: Session) -> String {
        let now = Date().timeIntervalSince1970
        if s.state == "waiting" || permissions.contains(where: { $0.sessionId == s.id }) { return "waiting" }
        if let f = extras[s.id]?.failure, f.at + 1 >= s.updated, now - f.at < Self.failureHold {
            if f.error == "rate_limit" { return prefs.outOfTokensState ? "limited" : "idle" }
            return prefs.errorState ? "failed" : "idle"
        }
        if s.state == "working" { return now - s.updated < Self.staleWorking ? "working" : "idle" }
        if s.state == "done" { return now - s.since < Self.doneHold ? "done" : "idle" }
        return "idle"
    }

    func sessions(in state: String) -> [Session] { sessions.filter { self.state(of: $0) == state } }

    var working: [Session] { sessions(in: "working") }
    var waiting: [Session] { sessions(in: "waiting") }
    var done: [Session] { sessions(in: "done") }

    /// Out of tokens for the whole account (from the status line), if that state is on.
    var accountLimitReset: Double? { prefs.outOfTokensState ? usage?.limitReset : nil }

    /// Sessions that are doing something worth showing in a list, most urgent first.
    var active: [Session] {
        let order = ["waiting": 0, "limited": 1, "failed": 2, "working": 3, "done": 4]
        return sessions.compactMap { s -> (Int, Session)? in
            guard let o = order[state(of: s)] else { return nil }
            return (o, s)
        }
        .sorted { $0.0 == $1.0 ? $0.1.updated > $1.1.updated : $0.0 < $1.0 }
        .map(\.1)
    }

    private func computeMood() -> Mood {
        let states = Set(sessions.map { state(of: $0) })
        if states.contains("waiting") || !permissions.isEmpty { return .waiting }
        if states.contains("limited") { return .limited }
        if accountLimitReset != nil && !states.contains("working") && !sessions.isEmpty { return .limited }
        if states.contains("failed") { return .failed }
        if states.contains("working") { return .working }
        if states.contains("done") { return .done }
        return .idle
    }

    /// The session the mascot is currently about: the one driving the mood, else the most recent.
    var focusSession: Session? {
        if let r = permissions.first, let s = sessions.first(where: { $0.id == r.sessionId }) { return s }
        let group = sessions(in: mood.rawValue)
        return (group.isEmpty ? sessions : group).max { $0.updated < $1.updated }
    }

    /// When the limit you've hit resets (account usage, else unknown).
    var limitReset: Double? { usage?.limitReset }

    /// Subagents running across all sessions, oldest first.
    var subagents: [Subagent] {
        sessions.flatMap { extras[$0.id]?.subagents ?? [] }.sorted { $0.started < $1.started }
    }

    /// Context or usage running out: the mascot starts to sweat.
    var isSweating: Bool {
        guard prefs.sweat else { return false }
        if let u = usage?.fiveHour, u >= 90, u < 100 { return true }
        if let s = focusSession {
            let (d, l) = details(for: s.id)
            if let d, let limit = l?.contextLimit, limit > 0, Double(d.contextTokens) / Double(limit) >= 0.85 { return true }
        }
        return false
    }

    /// A tool failed in the last few seconds while Claude works on.
    var recentToolFailure: Bool {
        let now = Date().timeIntervalSince1970
        return working.contains { (extras[$0.id]?.toolFailureAt).map { now - $0 < 3 } ?? false }
    }

    // MARK: Details (model, context, usage, project, name)

    func meta(_ sid: String) -> [String] {
        let url = Self.metaDir.appendingPathComponent(sid)
        return (try? String(contentsOf: url, encoding: .utf8))?.components(separatedBy: "\n") ?? []
    }

    private func cached(_ sid: String) -> (details: SessionDetails?, limits: Limits?, status: StatusInfo?) {
        let now = CACurrentMediaTime()
        if let c = detailCache[sid], now - c.at < 1 { return (c.details, c.limits, c.status) }
        var d: SessionDetails?
        let lines = meta(sid)
        if lines.count > 1 {
            var info = reader.details(transcript: lines[0]) ?? SessionDetails()
            // Lines 5-6 come from the hook; a session last seen by an older hook only has its folder.
            info.project = lines.count > 5 ? lines[4] : (lines[1] as NSString).lastPathComponent
            info.branch = lines.count > 5 ? lines[5] : ""
            d = info
        }
        var l: Limits?
        if let d { l = Limits.read(sessionId: sid, details: d) }
        let st = StatusInfo.read(Self.statusDir.appendingPathComponent("\(sid).json"))
        detailCache[sid] = (now, d, l, st)
        if detailCache.count > 32 { detailCache = detailCache.filter { now - $0.value.at < 60 } }
        return (d, l, st)
    }

    func details(for sid: String?) -> (SessionDetails?, Limits?) {
        guard let sid else { return (nil, nil) }
        let c = cached(sid)
        return (c.details, c.limits)
    }

    func status(for sid: String?) -> StatusInfo? {
        guard let sid else { return nil }
        return cached(sid).status
    }

    func projectName(for s: Session) -> String {
        if s.id == Self.chatId { return "Claude chat" }
        let p = details(for: s.id).0?.project ?? ""
        if !p.isEmpty { return p }
        // No project from the hooks: the folder Claude works in, else the app it runs in.
        if let f = extras[s.id]?.folder, !f.isEmpty, f != "/" { return f }
        let lines = meta(s.id)
        if lines.count > 1, !lines[1].isEmpty, lines[1] != "/" { return (lines[1] as NSString).lastPathComponent }
        if lines.count > 2, !lines[2].isEmpty,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: lines[2]).first?.localizedName {
            return "\(app) session"
        }
        return "Claude Code session"
    }

    /// The session's name: its title (as the Claude app shows it, or from /rename), else its project.
    func displayName(for s: Session) -> String {
        if s.id == Self.chatId { return chats.title.isEmpty ? "Claude chat" : chats.title }
        let t = details(for: s.id).0?.title ?? ""
        if !t.isEmpty { return t }
        let n = status(for: s.id)?.sessionName ?? ""
        return n.isEmpty ? projectName(for: s) : n
    }

    // MARK: Jump to a session

    /// Brings the app running a session to the front (Terminal, iTerm, VS Code, Claude...).
    func activate(_ session: Session?) {
        var target: NSRunningApplication?
        if let sid = (session ?? focusSession)?.id {
            let lines = meta(sid)
            // Walk up from the first ancestor still alive to the GUI app that owns it.
            let pids = (lines.count > 3 ? lines[3] : "").split(separator: " ").compactMap { pid_t($0) }
            if let live = pids.first(where: { kill($0, 0) == 0 }) { target = Self.guiApp(above: live) }
            if target == nil, lines.count > 2, !lines[2].isEmpty {
                target = NSRunningApplication.runningApplications(withBundleIdentifier: lines[2]).first
            }
        }
        if target == nil {   // no session info: fall back to the Claude desktop app if it's open
            target = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").first
        }
        // Same options as touchbar-claude, which is known to work from a background app.
        target?.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
    }

    private static func guiApp(above pid: pid_t) -> NSRunningApplication? {
        var p = pid
        for _ in 0..<20 where p > 1 {
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular { return app }
            p = parentPid(p)
        }
        return nil
    }

    private static func parentPid(_ pid: pid_t) -> pid_t {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }
}
