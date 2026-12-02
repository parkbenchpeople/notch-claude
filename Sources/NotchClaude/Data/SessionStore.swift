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
    static let doneHold: Double = 60            // celebrate this long, then go back to Ready
    static let staleWorking: Double = 20 * 60   // a "working" session that went quiet this long has died

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var mood: Mood = .idle
    @Published private(set) var animStart = CACurrentMediaTime()

    private var preview: (mood: Mood, until: Double)?
    var isPreview: Bool { preview != nil }

    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private let reader = TranscriptReader()
    private var detailCache: [String: (at: Double, details: SessionDetails?, limits: Limits?)] = [:]

    // MARK: Watching

    func start() {
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        watch()
        // Time changes the mood too (Done goes back to Ready after a minute), so look again
        // every couple of seconds even when no file changed. This also re-arms the watcher.
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.source == nil { self.watch() }
                self.refresh()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    /// The hook writes "<id>.tmp" and renames it, so every update is a change to the folder itself.
    private func watch() {
        let fd = open(Self.dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let source = self.source else { return }
                if !source.data.intersection([.delete, .rename]).isEmpty {
                    // The folder itself went away (uninstall, or a manual clean-up): watch again later.
                    source.cancel()
                    self.source = nil
                }
                self.refresh()
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    func refresh() {
        let list = Self.readSessions()
        if list != sessions { sessions = list }
        var m = Self.computeMood(list)
        if let p = preview {
            if CACurrentMediaTime() < p.until { m = p.mood } else { preview = nil }
        }
        setMood(m)
    }

    func startPreview(_ m: Mood) {
        preview = (m, CACurrentMediaTime() + (m == .done ? 20 : 12))
        mood = m                        // set directly so the animation restarts even for the same mood
        animStart = CACurrentMediaTime()
    }

    private func setMood(_ m: Mood) {
        guard m != mood else { return }
        mood = m
        animStart = CACurrentMediaTime()
    }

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
            if now - up > 12 * 3600 { try? fm.removeItem(at: url); continue }   // abandoned session
            out.append(Session(id: f, state: parts[0], since: since, workStart: ws, updated: up, tool: parts.count > 4 ? parts[4] : ""))
        }
        return out.sorted { $0.id < $1.id }
    }

    // MARK: Groups and mood

    var working: [Session] {
        let now = Date().timeIntervalSince1970
        return sessions.filter { $0.state == "working" && now - $0.updated < Self.staleWorking }
    }
    var waiting: [Session] { sessions.filter { $0.state == "waiting" } }
    var done: [Session] {
        let now = Date().timeIntervalSince1970
        return sessions.filter { $0.state == "done" && now - $0.since < Self.doneHold }
    }

    /// Sessions that are doing something worth showing in a list, most urgent first.
    var active: [Session] {
        waiting.sorted { $0.updated > $1.updated }
            + working.sorted { $0.updated > $1.updated }
            + done.sorted { $0.since > $1.since }
    }

    private static func computeMood(_ list: [Session]) -> Mood {
        let now = Date().timeIntervalSince1970
        if list.contains(where: { $0.state == "waiting" }) { return .waiting }
        if list.contains(where: { $0.state == "working" && now - $0.updated < staleWorking }) { return .working }
        if list.contains(where: { $0.state == "done" && now - $0.since < doneHold }) { return .done }
        return .idle
    }

    /// The session the mascot is currently about: the one driving the mood, else the most recent.
    var focusSession: Session? {
        let group: [Session]
        switch mood {
        case .waiting: group = waiting
        case .working: group = working
        case .done: group = done
        case .idle: group = sessions
        }
        return (group.isEmpty ? sessions : group).max { $0.updated < $1.updated }
    }

    // MARK: Details (model, context, usage, project)

    func meta(_ sid: String) -> [String] {
        let url = Self.metaDir.appendingPathComponent(sid)
        return (try? String(contentsOf: url, encoding: .utf8))?.components(separatedBy: "\n") ?? []
    }

    func details(for sid: String?) -> (SessionDetails?, Limits?) {
        guard let sid else { return (nil, nil) }
        let now = CACurrentMediaTime()
        if let c = detailCache[sid], now - c.at < 1 { return (c.details, c.limits) }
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
        detailCache[sid] = (now, d, l)
        if detailCache.count > 32 { detailCache = detailCache.filter { now - $0.value.at < 60 } }
        return (d, l)
    }

    func projectName(for s: Session) -> String {
        let p = details(for: s.id).0?.project ?? ""
        return p.isEmpty ? "Claude Code" : p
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
