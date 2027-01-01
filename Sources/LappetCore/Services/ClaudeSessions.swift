import AppKit

/// The Claude Code sessions running on this Mac: which one waits for you, which is working.
///
/// The list comes from `claude agents --json`, the command Claude Code documents for scripts
/// (https://code.claude.com/docs/en/agent-view). Lappet only reads that list. It changes no Claude
/// Code setting, installs no hook and never opens a conversation.
@MainActor
final class ClaudeSessions: ObservableObject {
    enum Status: Int, Sendable {
        /// Claude Code says it waits for you: a permission, a question, a dialog.
        case waiting
        /// It was working a moment ago and its turn has ended.
        case finished
        case working
        case idle
    }

    struct Session: Identifiable, Equatable, Sendable {
        let id: String
        var name: String
        /// Last part of the folder the session runs in.
        var folder: String
        var status: Status
        /// What it waits for, in Claude Code's words ("permission prompt", "input needed", …).
        var waitingFor: String?
        var pid: Int32?
        /// When the current status began, if Lappet saw it begin.
        var since: Date?
    }

    enum Problem: Equatable {
        case notInstalled, failed
    }

    /// Shown beside the closed notch.
    struct Announcement: Equatable {
        var session: Session
        /// How many more sessions are in the same state.
        var others: Int
    }

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var problem: Problem?
    @Published private(set) var loaded = false
    /// Sessions that started to wait, or finished, since you last looked at the Sessions workspace.
    @Published private(set) var unseen: Set<String> = []

    private let settings: AppSettings
    private let demo: Bool
    private var timer: Timer?
    private var checking = false
    private var lastSignature: Int?
    private var lastRun = Date.distantPast

    /// A turn shorter than this is not announced: you are probably looking at it.
    nonisolated static let shortTurn: TimeInterval = 20
    /// How long a finished turn stays beside the closed notch. A waiting session stays until seen.
    nonisolated static let finishedDisplay: TimeInterval = 12

    init(settings: AppSettings, demo: Bool = false) {
        self.settings = settings
        self.demo = demo
        if demo {
            sessions = Self.sorted(DemoData.claudeSessions())
            loaded = true
        }
    }

    /// Starts or stops with the setting.
    func update(enabled: Bool) {
        guard !demo else { return }
        guard enabled else {
            timer?.invalidate()
            timer = nil
            sessions = []
            unseen = []
            problem = nil
            loaded = false
            lastSignature = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    /// Called when the panel opens.
    func refresh() {
        guard timer != nil else { return }
        lastSignature = nil
        check()
    }

    /// You have looked at the list: nothing in it is news any more.
    func markSeen() {
        if !unseen.isEmpty { unseen = [] }
        guard !demo, sessions.contains(where: { $0.status == .finished }) else { return }
        sessions = Self.sorted(sessions.map { session in
            var session = session
            if session.status == .finished { session.status = .idle }
            return session
        })
    }

    /// Shows the live activity with the session that waits, without a real event (`preview:session`).
    func preview() {
        guard let waiting = sessions.first(where: { $0.status == .waiting || $0.status == .finished }) else { return }
        unseen.insert(waiting.id)
    }

    func announcement(at now: Date = Date()) -> Announcement? {
        Self.announcement(sessions: sessions, unseen: unseen, at: now)
    }

    // MARK: Reading the list

    /// Starting a program every two seconds would be wasteful, so first look at whether Claude Code
    /// has touched its folder of running sessions. Only the modification dates are used; the
    /// contents are not a documented format. Without that folder, ask every ten seconds.
    private func check() {
        guard !checking else { return }
        checking = true
        let known = lastSignature
        let age = Date().timeIntervalSince(lastRun)
        DispatchQueue.global(qos: .utility).async {
            let signature = Self.folderSignature()
            let needed = known == nil || signature != known || age > (signature == nil ? 10 : 30)
            let result = needed ? Self.runList() : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.checking = false
                    guard self.timer != nil, let result else { return }
                    self.lastSignature = signature
                    self.lastRun = Date()
                    self.apply(result)
                }
            }
        }
    }

    private func apply(_ result: Result<[Reported], ListError>) {
        switch result {
        case .success(let reported):
            let next = Self.merge(old: sessions, unseen: unseen, reported: reported, firstLoad: !loaded, at: Date())
            if next.sessions != sessions { sessions = next.sessions }
            if next.unseen != unseen { unseen = next.unseen }
            if problem != nil { problem = nil }
            if !loaded { loaded = true }
        case .failure(let error):
            let next: Problem = error == .notInstalled ? .notInstalled : .failed
            if problem != next { problem = next }
        }
    }

    enum ListError: Error {
        case notInstalled, failed
    }

    /// One entry of the JSON list. Every field is optional, so a change in one does not lose the rest.
    struct Reported: Decodable, Equatable, Sendable {
        var sessionId: String?
        var id: String?
        var pid: Int32?
        var name: String?
        var cwd: String?
        var status: String?
        var waitingFor: String?
        /// Background sessions only: working, blocked, done, failed or stopped.
        var state: String?

        var key: String? { sessionId ?? id ?? pid.map { "pid-\($0)" } }

        var mapped: Status {
            if status == "waiting" || state == "blocked" { return .waiting }
            if status == "busy" || (status == nil && state == "working") { return .working }
            return .idle
        }
    }

    nonisolated static func parse(_ data: Data) -> [Reported]? {
        try? JSONDecoder().decode([Reported].self, from: data)
    }

    /// Combines a fresh list with what was known: when each status began, which turns have just
    /// ended, and what is news.
    nonisolated static func merge(old: [Session], unseen: Set<String>, reported: [Reported], firstLoad: Bool,
                                  at now: Date) -> (sessions: [Session], unseen: Set<String>) {
        let known = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var news = unseen
        var result: [Session] = []
        var seenKeys = Set<String>()
        for item in reported {
            guard let key = item.key, seenKeys.insert(key).inserted else { continue }
            let before = known[key]
            var status = item.mapped
            if status == .idle, let before {
                if before.status == .finished {
                    status = .finished
                } else if before.status == .working,
                          before.since.map({ now.timeIntervalSince($0) >= shortTurn }) ?? true {
                    status = .finished
                }
            }
            let folder = item.cwd.map { ($0 as NSString).lastPathComponent } ?? ""
            let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var session = Session(id: key, name: name.isEmpty ? folder : name, folder: folder, status: status,
                                  waitingFor: item.waitingFor, pid: item.pid, since: firstLoad ? nil : now)
            if let before, before.status == status {
                session.since = before.since
            } else if status == .waiting || status == .finished {
                news.insert(key)
            } else {
                news.remove(key)
            }
            result.append(session)
        }
        return (sorted(result), news.intersection(seenKeys))
    }

    /// Waiting first, then finished, working and idle; the newest change first within each.
    nonisolated static func sorted(_ sessions: [Session]) -> [Session] {
        sessions.sorted { a, b in
            if a.status != b.status { return a.status.rawValue < b.status.rawValue }
            let first = a.since ?? .distantPast, second = b.since ?? .distantPast
            if first != second { return first > second }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    nonisolated static func announcement(sessions: [Session], unseen: Set<String>, at now: Date) -> Announcement? {
        let news = sessions.filter { unseen.contains($0.id) }
        let waiting = news.filter { $0.status == .waiting }
        if let first = waiting.first { return Announcement(session: first, others: waiting.count - 1) }
        let finished = news.filter { session in
            session.status == .finished && session.since.map { now.timeIntervalSince($0) < finishedDisplay } ?? false
        }
        return finished.first.map { Announcement(session: $0, others: finished.count - 1) }
    }

    nonisolated private static func folderSignature() -> Int? {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var hasher = Hasher()
        for file in files.sorted(by: { $0.path < $1.path }) {
            hasher.combine(file.lastPathComponent)
            hasher.combine((try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate)
        }
        return hasher.finalize()
    }

    /// Where the installers put `claude`. An app opened from Finder does not get your shell's PATH.
    nonisolated private static var searchFolders: [String] {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin",
                "\(home)/.npm-global/bin", "\(home)/.volta/bin", "\(home)/.bun/bin"]
    }

    nonisolated private static func runList() -> Result<[Reported], ListError> {
        guard let tool = searchFolders.map({ $0 + "/claude" }).first(where: FileManager.default.isExecutableFile) else {
            return .failure(.notInstalled)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["agents", "--json"]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (searchFolders + ["/usr/bin", "/bin"]).joined(separator: ":")
        // Ask for the local list only: no telemetry and no update check on Lappet's account.
        environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        environment["DISABLE_AUTOUPDATER"] = "1"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return .failure(.failed) }
        let giveUp = DispatchWorkItem { process.terminate() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10, execute: giveUp)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        giveUp.cancel()
        guard process.terminationStatus == 0, let list = parse(data) else { return .failure(.failed) }
        return .success(list)
    }

    // MARK: Going to a session

    /// Brings forward the app the session runs in: a terminal, an editor or the Claude app.
    func open(_ session: Session) {
        guard !demo, let pid = session.pid, let url = Self.owningApp(of: pid)?.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The nearest parent process that is a regular app.
    nonisolated private static func owningApp(of pid: Int32) -> NSRunningApplication? {
        var current = pid
        for _ in 0..<16 where current > 1 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular { return app }
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, current]
            guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
            current = info.kp_eproc.e_ppid
        }
        return nil
    }
}
