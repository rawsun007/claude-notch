import Foundation
import AppKit

// Live session lifecycle: staleness, removal, background agents, and returning focus.

extension AppState {
    var activeSessionCount: Int { activeSessions.count }

    var totalRunningAgentCount: Int {
        sessions.values.reduce(0) { $0 + $1.runningAgentCount }
    }

    var workingSessionCount: Int {
        activeSessions.filter { Self.isWorking(status: $0.status) }.count
    }

    /// Create-or-update the session entry for `id` (falling back to `cwd` when
    /// no session_id was supplied), then apply `mutate`. Stamps lastHookAt and
    /// bounds the dict so it can't grow without limit.
    ///
    /// `authoritativeCwd` must be true ONLY for the per-request metadata call,
    /// which carries this session's real cwd. The activity/prompt/response
    /// helpers fall back to the global `currentCwd`, which can belong to a
    /// *different* session — so they must NOT rewrite an existing entry's cwd,
    /// or two concurrent sessions cross-contaminate each other's project label.
    /// `create` must be true ONLY for the per-request metadata call. The
    /// activity/prompt/response helpers pass false so a stale transcript poll
    /// can't resurrect a session that already ended (SessionEnd removed it).
    /// `stampHook` is false only for the registry reconciler, which learns
    /// that a session EXISTS without learning that anything happened in it.
    /// Stamping there would make an idle session look freshly active and let
    /// it steal the header from the session you are actually working in.
    func upsertSession(id rawId: String, cwd: String, authoritativeCwd: Bool = false, create: Bool = false, stampHook: Bool = true, _ mutate: (inout LiveSession) -> Void) {
        var normCwd = cwd
        while normCwd.count > 1, normCwd.hasSuffix("/") { normCwd.removeLast() }
        let key = !rawId.isEmpty ? rawId : normCwd
        guard !key.isEmpty else { return }
        if sessions[key] == nil, !create { return }

        var session = sessions[key] ?? LiveSession(
            id: key,
            cwd: normCwd,
            project: (normCwd as NSString).lastPathComponent,
            status: "ready",
            activity: "",
            lastResponse: "",
            fullResponse: "",
            originatorBundleID: nil,
            lastHookAt: Date(),
            createdAt: Date()
        )
        if authoritativeCwd, !normCwd.isEmpty {
            session.cwd = normCwd
            session.project = (normCwd as NSString).lastPathComponent
        }
        if session.projectRoot == nil, !normCwd.isEmpty { session.projectRoot = normCwd }
        mutate(&session)
        if stampHook {
            let now = Date()
            session.activeSeconds += SessionRecord.activeIncrement(gap: now.timeIntervalSince(session.lastHookAt))
            session.lastHookAt = now
        }
        sessions[key] = session

        if sessions.count > sessionsMax {
            let drop = sessions.values
                .sorted { $0.lastHookAt < $1.lastHookAt }
                .prefix(sessions.count - sessionsMax)
                .map(\.id)
            for k in drop { sessions.removeValue(forKey: k) }
        }
    }

    /// Correct the folder a session was started in from where its transcript is
    /// filed.
    ///
    /// The first folder we hear about is usually the right one, but not when the
    /// app opened halfway through a session that had already moved. A transcript
    /// path that names no project folder says nothing, and the first folder
    /// stands.
    func noteProjectRoot(sessionId: String, cwd: String, transcriptPath: String) {
        guard let folder = ProjectInstructions.transcriptFolder(in: transcriptPath) else { return }
        let key = sessionKey(sessionId: sessionId, cwd: cwd)
        guard let session = sessions[key] else { return }
        if let root = session.projectRoot,
           ProjectInstructions.transcriptFolderName(for: root) == folder { return }
        let root = ProjectInstructions.startFolder(cwd: Self.normalizedCwd(cwd), transcriptFolder: folder) ?? ""
        if session.projectRoot != root { sessions[key]?.projectRoot = root }
    }

    /// Whether the app is frontmost. `NSApp` is an implicitly-unwrapped
    /// optional that is nil when no NSApplication has been created, which is
    /// the case under XCTest — so reading `.isActive` off it directly crashes
    /// any test that reaches a notification-mirroring branch.
    static var appIsActive: Bool { NSApp?.isActive == true }

    /// Whether this session is between PreCompact and its next event, i.e.
    /// Claude Code is summarising the conversation right now. Looked up by
    /// session_id, falling back to cwd the same way `upsertSession` keys do.
    func isCompacting(sessionId: String, cwd: String) -> Bool {
        var normCwd = cwd
        while normCwd.count > 1, normCwd.hasSuffix("/") { normCwd.removeLast() }
        let key = !sessionId.isEmpty ? sessionId : normCwd
        if let s = sessions[key] { return s.isCompacting }
        // A session_id we have never seen can still be one we track under its
        // cwd (no id was carried when it was created).
        return sessions[normCwd]?.isCompacting ?? false
    }

    static func statusSnippet(from text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        let currentLine = lines.reversed().first {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } ?? text
        let compact = currentLine
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(compact.prefix(240))
    }

    static func statusLabel(fromActivity label: String) -> String {
        let tool = label.split(separator: ":", maxSplits: 1).first.map(String.init) ?? label
        switch tool {
        case "Bash":                  return "running Bash"
        case "Read":                  return "reading"
        case "Edit", "MultiEdit":     return "editing"
        case "Write", "NotebookEdit": return "writing"
        case "Grep", "Glob", "LS":    return "searching files"
        case "WebFetch":              return "fetching"
        case "WebSearch":             return "searching web"
        case "TodoWrite":             return "updating todos"
        case "Task", "TaskCreate":    return "delegating"
        case "TaskUpdate":            return "tracking task"
        case "TaskList", "TaskGet":   return "checking tasks"
        case "ExitPlanMode":          return "waiting approval"
        case "Skill":                 return "loading skill"
        default:
            let clean = tool.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? "working" : "using \(clean)"
        }
    }

    // Override noteActivity to stamp its own time so the IdlePill can pick
    // the most-recent signal.
    func setLastActivityTimestamp() {
        lastActivityAt = Date()
    }

    // MARK: - Compose (send message to Claude)

    /// Hotkey entry point. Doesn't barge in on an active permission /
    /// question prompt — those are time-sensitive and dismissing them
    /// would be worse than the hotkey appearing to do nothing.
    func summonCompose() {
        switch mode {
        case .permission, .question:
            play(.blocked)
            return
        default:
            beginCompose()
        }
    }

    func refreshBackgroundAgents() {
        let agents = BackgroundAgentReader.read()
        guard agents != backgroundAgents else { return }
        backgroundAgents = agents

        // Stamp the sessions we already know about, so their rows can say what
        // they are and what they were asked to do.
        let byId = Dictionary(uniqueKeysWithValues: agents.map { ($0.sessionId, $0) })
        for (key, var session) in sessions {
            guard let agent = byId[session.id] ?? byId[key] else { continue }
            guard session.backgroundAgentId != agent.id else { continue }
            session.backgroundAgentId = agent.id
            session.backgroundIntent = agent.intent
            sessions[key] = session
        }
    }

    // MARK: - Registry (sessions that never spoke to us)

    /// Reconcile the notch's session list with Claude Code's own registry of
    /// running sessions (see SessionRegistry).
    ///
    /// Two things come out of it. Sessions the app has never heard from — one
    /// started before the app launched, or in a project whose settings never
    /// got the hooks — appear instead of being invisible. And a session whose
    /// process is gone is removed at once, rather than sitting in the list
    /// until the staleness window decides it has been quiet long enough.
    /// Poll the registry. Slow on purpose: it is a directory read of a handful
    /// of small files, and sessions do not start and stop often enough to want
    /// it faster. Also runs on the staleness heartbeat, so a busy machine
    /// reconciles more often than an idle one.
    func ensureRegistryTimer() {
        guard registryTimer == nil else { return }
        refreshSessionRegistry()
        // Immediately too, not only on the tick: a reading restored from the
        // last run can already be expired, and waiting twenty seconds to say so
        // means the notch paints a dead window first.
        expireStaleLimitWindows()
        registryTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshSessionRegistry()
                // A window resets whether or not anything is running, and the
                // status line that would tell us only arrives when a session
                // redraws. Without a tick of its own, an expired reading sits
                // on screen until the next session starts, which can be the
                // next day.
                self?.expireStaleLimitWindows()
                self?.adviseWorktreeIfNeeded()
            }
        }
    }

    func refreshSessionRegistry() {
        let entries = SessionRegistry.read()
        let live = Set(entries.map(\.sessionId))

        // Gone: it was in the registry when we last looked and is not there
        // now, which means its process exited. A pid is a fact; silence is a
        // guess, and the guess is what the staleness timer has to make.
        let vanished = registrySessionIds.subtracting(live)
        if !vanished.isEmpty {
            for id in vanished {
                guard let session = sessions[id] else { continue }
                archiveSession(session)
                sessions.removeValue(forKey: id)
            }
            resyncCurrentSession()
        }
        registrySessionIds = live

        for entry in entries { adopt(entry) }
    }

    /// Fold one registry entry into the session list.
    ///
    /// Everything a hook can say is better than what the registry can, so this
    /// only fills gaps: it never overwrites an activity, a status or a title a
    /// hook (or the status line) already supplied, and it does not stamp
    /// `lastHookAt` — the registry says a session EXISTS, not that it just did
    /// something, and the newest hook is what decides which session the header
    /// follows.
    func adopt(_ entry: SessionRegistry.Entry) {
        // A session that reached us without a session_id is filed under its
        // cwd. Adopting the registry entry under its real id would list the
        // same session twice, once per key.
        let cwdKeyed = sessions.values.first { $0.id == entry.cwd && !entry.cwd.isEmpty }
        let key = cwdKeyed?.id ?? entry.sessionId

        // One process is one session. A pid that now reports a different
        // session id (a resume or clear in place that no hook told us about)
        // replaces its old row instead of standing next to it.
        let superseded = sessions.values
            .filter { $0.pid == entry.pid && $0.id != key }
            .map(\.id)
        for id in superseded {
            if let old = sessions[id] { archiveSession(old) }
            sessions.removeValue(forKey: id)
        }
        if !superseded.isEmpty { resyncCurrentSession() }

        let known = sessions[key] != nil

        upsertSession(id: key, cwd: entry.cwd, create: true, stampHook: false) { s in
            s.cliVersion = entry.version
            s.pid = entry.pid
            // The registry has confirmed this process exists, so staleness
            // stops guessing about it: a session can sit idle for an hour and
            // still be a session you are in.
            s.isRegistryLive = true
            if s.title.isEmpty { s.title = entry.name }
            // Status only for a session no hook has described. A hook knows
            // which tool is running; "busy" would replace that with less.
            if !known || s.activity.isEmpty {
                s.status = SessionRegistry.statusLabel(entry.status)
            }
        }

        if !known {
            // Nothing else will fetch these for a session that has never fired
            // a hook at us.
            refreshGitBranch(cwd: entry.cwd, sessionId: key)
            refreshSandbox(cwd: entry.cwd, sessionId: key)
            ensureStaleTimer()
        }
    }

    /// A background agent said it needs input, or that it finished.
    func noteAgentNotice(_ notice: AgentNotice, sessionId: String) {
        guard !sessionId.isEmpty else { return }
        upsertSession(id: sessionId, cwd: currentCwd) { s in
            s.agentNeedsInput = (notice == .needsInput)
        }
        // The roster is how we know it is a background agent at all, and a notice
        // is the moment it is most worth being right about.
        refreshBackgroundAgents()
    }

    /// Background agents currently blocked on you.
    var blockedAgents: [LiveSession] {
        sessions.values.filter { $0.agentNeedsInput && !$0.backgroundAgentId.isEmpty }
    }

    /// Open a background agent in a terminal. It has no terminal of its own, so
    /// this is the only way to see it or answer it.
    func attachBackgroundAgent(id: String, cwd: String) {
        // Attaching answers it, so it is no longer waiting on you.
        for (key, var session) in sessions where session.backgroundAgentId == id {
            session.agentNeedsInput = false
            sessions[key] = session
        }
        guard !id.isEmpty else { return }
        TerminalAutomator.attachAgent(id: id, in: cwd)
    }

    func ensureStaleTimer() {
        guard staleTimer == nil else { return }
        staleTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkStale()
                self?.checkLongRun()
                // Same heartbeat: an agent can start or die without any hook
                // reaching us (it is a daemon, not a terminal), and a session
                // can exit without one either.
                self?.refreshBackgroundAgents()
                self?.refreshSessionRegistry()
                // And a session that was waiting out a usage limit and never
                // woke up. Nothing happening is not an event, so this is the
                // only thing that can notice it.
                self?.checkForStalledUsageLimits()
                // And the task list on disk, which is the only source that
                // survives a restart or a session the hooks never reached.
                self?.refreshTaskStore()
                // And whether the projects being worked in tell their agent
                // anything. Once per project, after enough work to know this is
                // real rather than a one-line question in a scratch directory.
                self?.adviseProjectInstructionsForLiveSessions()
            }
        }
    }

    /// A session is dead if its terminal app has quit (so a Stop hook will
    /// never come — e.g. the user killed the terminal mid-run) or it has gone
    /// silent past the stale window.
    private func isSessionDead(_ s: LiveSession, cutoff: Date) -> Bool {
        // The registry has seen this session's process alive. That beats every
        // heuristic below it: a session you are sitting in, thinking about what
        // to type, is quiet for exactly the same reason a dead one is.
        if s.isRegistryLive { return false }
        if s.lastHookAt <= cutoff { return true }
        if let bid = s.originatorBundleID, !bid.isEmpty,
           NSRunningApplication.runningApplications(withBundleIdentifier: bid).isEmpty {
            return true
        }
        return false
    }

    /// After one or more sessions are removed, keep the global "current" mirror
    /// honest: if the session it pointed at is gone, re-point at the newest
    /// survivor, or collapse the notch to idle when nothing is left.
    private func resyncCurrentSession() {
        // Still pointing at a live session? Nothing to do. Prefer the session-id
        // identity (cwd can be shared by two terminals in the same project).
        let currentAlive = (!currentSessionId.isEmpty && sessions[currentSessionId] != nil)
            || (currentSessionId.isEmpty && sessions.values.contains { $0.cwd == currentCwd })
        guard !currentAlive else { return }
        // Pick the most-recently-active survivor explicitly by lastHookAt.
        // (Don't use activeSessions.first — that list is ordered by createdAt for
        // stable row display, so .first is the oldest session, not the newest.)
        if let newest = activeSessions.max(by: { $0.lastHookAt < $1.lastHookAt }) {
            currentSessionId = newest.id
            currentCwd = newest.cwd
            currentProject = newest.project
            lastActivity = newest.activity
            // Approximate: this session's last hook is the best start we have for
            // a run we did not watch begin. Off by seconds, never by minutes.
            activityStartedAt = newest.activity.isEmpty ? nil : newest.lastHookAt
            claudeActionStatus = newest.status
            lastClaudeResponse = newest.lastResponse
            fullClaudeResponse = newest.fullResponse
            currentContextPercent = newest.contextPercent
            currentContextTokens = newest.contextTokens
            currentCostUSD = newest.sessionCostUSD
            if !newest.model.isEmpty { currentModel = newest.model }
            currentPermissionMode = newest.permissionMode
        } else {
            currentSessionId = ""
            currentProject = ""
            currentCwd = ""
            lastActivity = ""
            activityStartedAt = nil
            lastUserPrompt = ""
            claudeActionStatus = lastClaudeResponse.isEmpty ? "ready" : "last reply"
            lastHookAt = nil
            currentContextPercent = 0
            currentContextTokens = 0
            currentCostUSD = 0
            currentModel = ""
            currentPermissionMode = ""
        }
    }

    /// A Claude Code session ended (SessionEnd hook — Ctrl+C / Ctrl+D / exit).
    /// Drop it immediately instead of waiting for the stale window.
    func removeSession(sessionId: String, cwd: String = "") {
        var keys: [String] = []
        if !sessionId.isEmpty, sessions[sessionId] != nil { keys.append(sessionId) }
        var normCwd = cwd
        while normCwd.count > 1, normCwd.hasSuffix("/") { normCwd.removeLast() }
        if !normCwd.isEmpty, sessions[normCwd] != nil { keys.append(normCwd) }
        guard !keys.isEmpty else { return }
        for k in keys { if let s = sessions[k] { archiveSession(s) } }
        for k in keys { sessions.removeValue(forKey: k) }
        resyncCurrentSession()
        if sessions.isEmpty {
            staleTimer?.invalidate()
            staleTimer = nil
        }
    }

    private func checkStale() {
        // Drop sessions whose terminal has been killed/closed, or that have
        // gone silent past the stale window, so the per-session list reflects
        // only what's actually running.
        let sessionCutoff = Date().addingTimeInterval(-projectStaleAfter)
        let dead = sessions.filter { isSessionDead($0.value, cutoff: sessionCutoff) }.map(\.key)
        if !dead.isEmpty {
            for k in dead { if let s = sessions[k] { archiveSession(s) } }
            for k in dead { sessions.removeValue(forKey: k) }
            resyncCurrentSession()
            if sessions.isEmpty {
                staleTimer?.invalidate()
                staleTimer = nil
                return
            }
        }

        guard let last = lastHookAt else { return }
        let age = Date().timeIntervalSince(last)
        if age > projectStaleAfter {
            // Full clear — terminal is almost certainly closed.
            currentProject = ""
            currentCwd = ""
            lastActivity = ""
            activityStartedAt = nil
            lastUserPrompt = ""
            claudeActionStatus = lastClaudeResponse.isEmpty ? "ready" : "last reply"
            lastHookAt = nil
            staleTimer?.invalidate()
            staleTimer = nil
        } else if age > activityStaleAfter {
            // Just drop the volatile fields.
            if !lastActivity.isEmpty { lastActivity = "" }
            if activityStartedAt != nil { activityStartedAt = nil }
            if !lastUserPrompt.isEmpty { lastUserPrompt = "" }
            if !lastClaudeResponse.isEmpty {
                claudeActionStatus = "last reply"
            }
        }
    }

    func openLastApp() {
        frontmost.activateLastApp()
    }

    func openOriginator(_ bundleID: String?) {
        let me = Bundle.main.bundleIdentifier
        // Discard a captured originator that points back at *us* — happens
        // whenever the notch panel was key at hook-fire time. Also discard
        // an originator whose process is no longer running.
        if let bid = bundleID, bid != me,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first,
           !app.isTerminated {
            AppActivation.bringToFront(app)
            return
        }
        frontmost.activateLastApp()
    }

    func returnKeyboardToTerminal(preferred: String? = nil) {
        if suppressReturnToApp { suppressReturnToApp = false; return }
        switch mode {
        case .permission, .question, .compose, .completed, .responseDetail, .history:
            return   // still interactive — keep keyboard on the notch
        default:
            break
        }
        let bid = preferred ?? lastOriginatorBundleID
        openOriginator(bid)
    }

    /// After the user CLOSES a panel they opened themselves (history, the response
    /// detail, an export), return to whatever app they were actually using —
    /// which is the last app that was frontmost before the notch took focus, not
    /// the terminal that happened to run Claude. Closing history from a
    /// full-screen browser must land you back in that browser, not yank you into
    /// the terminal.
    func returnToPreviousApp() {
        if suppressReturnToApp { suppressReturnToApp = false; return }
        switch mode {
        case .permission, .question, .compose, .completed, .responseDetail, .history:
            return   // another interactive card is still up — keep focus here
        default:
            break
        }
        frontmost.activateLastApp()
    }
}
