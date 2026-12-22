import Foundation
import AppKit
import UniformTypeIdentifiers

// The single source of truth the UI reads. This file holds the settings enums
// and the stored state itself; the behaviour that reads and mutates that state
// lives in the AppState+*.swift extensions (pet, usage, budget, git, task
// meter, sessions, compose, history, export, queues, alerts, sound). The value
// types moved to SessionModels / UsageModels / RequestModels.

/// An individual item that can appear in the always-visible bottom status bar.
/// The user picks up to two. Order is preserved (first item on the left).
/// Every moment the app makes a noise, as something the user can retune or
/// silence on its own. A prompt appearing is worth hearing; the tick that
/// confirms your own keypress often is not, and before this the only way to
/// stop it was to mute everything.
///
/// `defaultSound` is nil for the two events that follow the alert sound (or the
/// per-tool sound) rather than owning one, so changing the alert sound keeps
/// changing them, exactly as it did before.
enum SoundEvent: String, CaseIterable, Identifiable {
    case permission, question, completed, autoApproved
    case approved, dismissed, messageSent, blocked

    var id: String { rawValue }

    var label: String {
        switch self {
        case .permission:   return "Permission prompt"
        case .question:     return "Question prompt"
        case .completed:    return "Task finished"
        case .autoApproved: return "Auto-approved action"
        case .approved:     return "You allowed or answered"
        case .dismissed:    return "You denied or dismissed"
        case .messageSent:  return "Message sent to the terminal"
        case .blocked:      return "Hotkey ignored"
        }
    }

    var detail: String {
        switch self {
        case .permission:   return "Claude is asking to run something"
        case .question:     return "Claude is asking you to choose"
        case .completed:    return "A task finished and the card appeared"
        case .autoApproved: return "An action matched an always-allow rule"
        case .approved:     return "Confirming your own tap or keypress"
        case .dismissed:    return "Confirming a deny or an Esc"
        case .messageSent:  return "The composer typed into your session"
        case .blocked:      return "The composer hotkey while a prompt is up"
        }
    }

    /// nil means "whatever the alert sound is", which is what these did before
    /// they were listed separately.
    var defaultSound: String? {
        switch self {
        case .permission, .question: return nil
        case .completed:    return "Glass"
        case .autoApproved: return "Pop"
        case .approved:     return "Tink"
        case .dismissed:    return "Pop"
        case .messageSent:  return "Tink"
        case .blocked:      return "Funk"
        }
    }
}

/// Groups tools into a handful of categories, each with its own alert sound
/// when "Per-tool sounds" is on. Users can override the default per category.
enum ToolSoundCategory: String, CaseIterable, Identifiable {
    case bash, edit, write, notification, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bash:         return "Shell commands"
        case .edit:         return "Edits"
        case .write:        return "New files"
        case .notification: return "Notifications"
        case .other:        return "Everything else"
        }
    }

    var detail: String {
        switch self {
        case .bash:         return "Bash"
        case .edit:         return "Edit, MultiEdit"
        case .write:        return "Write, NotebookEdit"
        case .notification: return "Notification prompts"
        case .other:        return "All other tools"
        }
    }

    var defaultSound: String {
        switch self {
        case .bash:         return "Funk"
        case .edit:         return "Pop"
        case .write:        return "Tink"
        case .notification: return "Submarine"
        case .other:        return "Funk"
        }
    }

    static func category(for tool: String) -> ToolSoundCategory {
        switch tool {
        case "Bash":                  return .bash
        case "Edit", "MultiEdit":     return .edit
        case "Write", "NotebookEdit": return .write
        case "Notification":          return .notification
        default:                      return .other
        }
    }
}

enum StatusBarItem: String, Codable, CaseIterable {
    case fiveHourLimit  // real 5-hour plan-limit usage % (from Claude Code statusLine)
    case weeklyLimit    // real weekly plan-limit usage %
    case sessionCost    // estimated current-session $ cost
    case credits        // paid usage credits spent this period (only when enabled)

    var barLabel: String {
        switch self {
        case .fiveHourLimit: return L("5H", comment: "Two-letter status bar label for the five-hour limit")
        case .weeklyLimit:   return L("WK", comment: "Two-letter status bar label for the weekly limit")
        case .sessionCost:   return L("$", comment: "Status bar label for the session cost, a currency symbol")
        case .credits:       return L("CR", comment: "Two-letter status bar label for paid usage credits")
        }
    }

    var menuLabel: String {
        switch self {
        case .fiveHourLimit: return L("5h plan limit", comment: "Menu item naming the five-hour usage window")
        case .weeklyLimit:   return L("Weekly plan limit", comment: "Menu item naming the weekly usage window")
        case .sessionCost:   return L("Session cost (estimated $)", comment: "Menu item naming the session cost readout")
        case .credits:       return L("Usage credits (only while they are on)", comment: "Menu item naming the paid-credit readout")
        }
    }
}

enum NotchMode: Equatable {
    case idle
    case thinking(label: String)
    case permission(PermissionRequest)
    case completed(CompletedTask)
    case question(QuestionRequest)
    case compose
    case responseDetail
    case history
    case autoInfo(PermissionRequest)   // auto-approved: show what changed, no buttons
}


enum NotchTitleMode: String, Codable, CaseIterable {
    case claude, project, custom
}

@MainActor
final class AppState: ObservableObject {
    static let statusEntityName = "Claude"

    // Notch title personalisation (issue #6). Persisted.
    @Published var notchTitleMode: NotchTitleMode = .claude
    @Published var customNotchTitle: String = ""

    /// The label shown as the first segment of the notch title, resolved from
    /// the user's preference. Falls back to "Claude" when the chosen source is
    /// empty (no active project, or a blank custom string).
    var entityName: String {
        switch notchTitleMode {
        case .claude:
            // Agent-aware, derived from the ACTIVE SESSIONS (not currentModel,
            // which only Claude's status line sets — a Codex-only session would
            // otherwise read "Claude"). All one agent -> its name; mixed agents
            // -> the neutral app name so we never claim a single wrong agent.
            let agents = Set(activeSessions.compactMap {
                $0.model.isEmpty ? nil : AgentKind.infer(fromModel: $0.model)
            })
            if agents.count > 1 { return AppInfo.displayName }
            if let only = agents.first { return only.notchLabel }
            return currentModel.isEmpty ? Self.statusEntityName
                                        : AgentKind.infer(fromModel: currentModel).notchLabel
        case .project:
            return currentProject.isEmpty ? Self.statusEntityName : currentProject
        case .custom:
            let t = customNotchTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? Self.statusEntityName : t
        }
    }

    /// Who to name on a "… finished" card for one session. Unlike `entityName`
    /// this is per-session, so a Codex turn never reports "Claude finished"
    /// while a Claude session is also open. A custom notch title still wins:
    /// if the user named the assistant in settings, that is its name here too.
    func completionEntityName(sessionId: String, cwd: String = "") -> String {
        if notchTitleMode == .custom {
            let t = customNotchTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }
        return sessionAgent(sessionId: sessionId, cwd: cwd).notchLabel
    }

    /// The agent that ran a session, from its model. Sessions are keyed by id,
    /// or by cwd when the hook carried no id, so try both. Falls back to the
    /// status line's model, then to Claude (the home agent).
    func sessionAgent(sessionId: String, cwd: String = "") -> AgentKind {
        var normCwd = cwd
        while normCwd.count > 1, normCwd.hasSuffix("/") { normCwd.removeLast() }
        let model = sessions[sessionId]?.model
            ?? (normCwd.isEmpty ? nil : sessions[normCwd]?.model)
            ?? ""
        if !model.isEmpty { return AgentKind.infer(fromModel: model) }
        return currentModel.isEmpty ? .claude : AgentKind.infer(fromModel: currentModel)
    }

    func setNotchTitleMode(_ mode: NotchTitleMode) {
        notchTitleMode = mode
        schedulePersist()
    }

    /// Set the custom label and switch to custom mode in one step (used by the
    /// "Custom…" menu input and onboarding). A blank string reverts to the
    /// default.
    func setCustomNotchTitle(_ s: String) {
        customNotchTitle = s.trimmingCharacters(in: .whitespacesAndNewlines)
        notchTitleMode = customNotchTitle.isEmpty ? .claude : .custom
        schedulePersist()
    }

    /// Set ONLY the custom title text, leaving the mode alone. Used by the
    /// Settings field, which has its own mode picker: switching the mode there
    /// must not be undone just because the field is momentarily empty (that made
    /// the field disappear mid-edit). Stored raw; callers trim at display time.
    func setCustomTitleText(_ s: String) {
        customNotchTitle = s
        schedulePersist()
    }

    @Published var mode: NotchMode = .idle
    // Hard ceiling on the pending queues. Each entry is a card awaiting a
    // decision; a real user never has more than a handful outstanding. The cap
    // exists so a misbehaving (or hostile) local process spraying blocking hooks
    // can't grow these without bound. Trimming keeps the newest, dropping the
    // stalest, so the cards you'd actually act on survive.
    private let queueMax = 64
    @Published var permissionQueue: [PermissionRequest] = [] {
        didSet { if permissionQueue.count > queueMax { permissionQueue = Self.capFront(permissionQueue, to: queueMax) } }
    }
    @Published var completedQueue: [CompletedTask] = [] {
        didSet { if completedQueue.count > queueMax { completedQueue = Self.capFront(completedQueue, to: queueMax) } }
    }
    @Published var questionQueue: [QuestionRequest] = [] {
        didSet { if questionQueue.count > queueMax { questionQueue = Self.capFront(questionQueue, to: queueMax) } }
    }

    /// The newest `max` entries of `arr`, dropping the stalest (front) when it
    /// overruns. The payload-fed queues share this so one misbehaving (or
    /// hostile) local process spraying blocking hooks can't grow them unbounded.
    /// The didSets guard the assignment with a count check so the trimmed value
    /// (now at `max`) doesn't re-enter the @Published setter and recurse.
    nonisolated static func capFront<T>(_ arr: [T], to max: Int) -> [T] {
        arr.count > max ? Array(arr.suffix(max)) : arr
    }
    @Published var allowRules: Set<AllowRule> = []
    @Published var isHovering: Bool = false
    /// True while a file or folder is being dragged over the notch, so the card
    /// can open into a black drop panel showing the drop zone.
    @Published var isDropTarget: Bool = false
    /// True while the drag is right over the drop-zone icon itself (the inner
    /// target), so it can glow green as a "let go here" cue. Blue otherwise.
    @Published var isDropHot: Bool = false

    /// A file or folder was dropped on the notch: open a Claude Code session
    /// where it lives. A folder opens Claude in that folder; a file opens Claude
    /// in its parent folder and hands the file straight to Claude as an @-mention,
    /// so a dropped file lands you in a session already looking at it.
    private var lastDropLaunch: Date = .distantPast
    /// Hover is ignored until this time — set just after a drop so the notch does
    /// not immediately re-open under the still-parked cursor.
    var suppressHoverUntil: Date = .distantPast
    func handleDrop(urls: [URL]) {
        isDropTarget = false
        isDropHot = false
        guard let url = urls.first,
              let launch = Self.dropLaunch(for: url, isDirectory: Self.isDirectory(url)) else {
            return
        }
        // A single drop can be delivered more than once (the async provider load
        // resolves multiple representations of one folder, or the delegate fires
        // twice), which was opening Claude in two terminals. Debounce: ignore a
        // second launch within a second of the last.
        let now = Date()
        guard now.timeIntervalSince(lastDropLaunch) > 1.0 else { return }
        lastDropLaunch = now
        // Right after a drop the cursor is still sitting over the notch, so the
        // hover check would instantly re-open it as the normal status card — the
        // notch flickered open/closed twice. Suppress hover briefly so the drop
        // panel just closes cleanly.
        suppressHoverUntil = now.addingTimeInterval(0.7)
        isHovering = false
        // Only ask which agent when Codex is actually enabled. Otherwise this is
        // plain Claude ClaudeNotch: a drop just opens Claude Code, no prompt.
        guard HookInstaller.isCodexInstalled else {
            TerminalAutomator.startClaude(in: launch.dir, message: launch.message)
            return
        }
        let dir = launch.dir, message = launch.message
        let folder = (dir as NSString).lastPathComponent
        let q = AskQuestion(
            header: "Open folder",
            text: "Open “\(folder)” in which agent?",
            multiSelect: false,
            options: [AskOption(label: "Claude Code", description: ""),
                      AskOption(label: "Codex", description: "")],
            allowsCustomAnswer: false)
        enqueueQuestion(QuestionRequest(questions: [q], source: "ClaudeNotch", cwd: dir, resolver: { [weak self] answers in
            let pick = answers?.first?.first ?? ""
            Task { @MainActor in
                guard let self else { return }
                // Don't let the notch reactivate the previous (maybe full-screen)
                // app; we're opening a terminal on the current Space instead.
                self.suppressReturnToApp = true
                if pick == "Codex" { TerminalAutomator.startCodex(in: dir) }
                else if pick == "Claude Code" { TerminalAutomator.startClaude(in: dir, message: message) }
                else { self.suppressReturnToApp = false }   // cancelled: normal focus return
            }
        }))
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Where to open Claude for a dropped path, and what to say. A folder opens a
    /// session there; a file opens one in its parent and hands the file to Claude
    /// as an @-mention, so you land already looking at it. Pure and testable.
    nonisolated static func dropLaunch(for url: URL, isDirectory: Bool) -> (dir: String, message: String?)? {
        guard !url.path.isEmpty else { return nil }
        if isDirectory { return (url.path, nil) }
        return (url.deletingLastPathComponent().path, "@\(url.lastPathComponent)")
    }

    // User preferences (persisted).
    @Published var autoApprove: Bool = false   // auto-allow every permission
    @Published var soundMuted: Bool = false     // silence all notch sounds

    // Usage stats — all-time (persisted) + this-session (in-memory).
    @Published var stats = UsageStats()
    var sessionTools = 0
    var sessionAllowed = 0
    var sessionDenied = 0

    // Timed auto-approve: when set, auto-approve turns itself off at this time.
    // Not persisted, so a restart always reverts to the permanent toggle.
    @Published var autoApproveUntil: Date? = nil
    /// What Auto-Approve covers. Persisted; Everything by default, which is
    /// what the switch always meant before there was a choice.
    @Published var autoApproveScope: AutoApproveScope = .everything
    /// What Auto-Approve does with destructive commands. Persisted; Show the
    /// card by default, as before. Moving to `.allow` needs the owner's
    /// authentication (see setAutoApproveDangerous).
    @Published var autoApproveDangerous: AutoApproveDangerous = .ask
    /// Why the last attempt to allow destructive commands did not go through.
    @Published var autoApproveDangerousMessage: String?
    /// Cards waiting for Auto-Approve's own biometric prompt, and whether one
    /// is up now (AppState+Queues.queueAutoBiometric).
    var autoBiometricPending: [UUID] = []
    var autoBiometricBusy = false
    var autoApproveTimer: Timer?

    // Snooze: suppress non-blocking cards (notification + completed) until this
    // time. Blocking permission cards always show — Claude is waiting on them.
    @Published var snoozedUntil: Date? = nil
    var snoozeTimer: Timer?
    var isSnoozed: Bool {
        if let until = snoozedUntil { return until > Date() }
        return false
    }

    // Sound preferences (persisted).
    @Published var alertSound: String = "Funk"
    @Published var perToolSounds: Bool = false
    // Keep replaying a waiting card's alert until it is answered
    // (RingUntilAnswered). Off unless the user turns it on in Settings > Sounds.
    @Published var ringUntilAnswered: Bool = AppState.ringUntilAnsweredDefault
    @Published var ringInterval: TimeInterval = RingUntilAnswered.defaultInterval
    nonisolated static let ringUntilAnsweredDefault = false
    /// Which sound each tool category and each event plays. Read freely; change
    /// it only through updateSoundPrefs, so a preference cannot be set and then
    /// quietly not saved.
    /// How many times each exact command has been approved by hand, keyed the
    /// way an always-allow rule would be. Drives the suggestion on the card.
    /// Persisted, capped (see AppState+Suggestions).
    @Published var repeatApprovals: [String: Int] = [:]

    /// Tasks that finished while nobody was at the machine, waiting to be
    /// announced once on return. Not persisted: coming back tomorrow to "4
    /// tasks finished while you were away" is not news, it is a stale receipt.
    @Published var completedWhileAway: Int = 0
    /// How idle the machine is, in seconds. A property so tests can hand the
    /// away logic a number instead of waiting three minutes for one.
    var idleSecondsProvider: () -> TimeInterval = { AppState.systemIdleSeconds() }
    static let repeatApprovalsCap = 64
    /// Directories a single session may accumulate from /add-dir. Capped like
    /// every other payload-fed collection: the paths come from a hook.
    static let addedDirectoriesMax = 32

    @Published private(set) var soundPrefs = SoundPreferences()

    /// The one way to change a sound preference. Everything that persists lives
    /// on the other side of this call, so no caller has to remember it.
    func updateSoundPrefs(_ change: (inout SoundPreferences) -> Void) {
        change(&soundPrefs)
        schedulePersist()
    }
    @Published var persistentNotchDisplay: Bool = false
    // Pet mode: the idle icon is the animated Claude Code mascot, and it lives
    // its own little life in and around the notch while the notch is at rest.
    // Behaviour and pose come from PetEngine; this class only owns the clock,
    // the interaction inputs, and the gate that keeps the pet out of the way.
    @Published var petEnabled: Bool = true
    /// Whether the pet performs on its OWN, unprompted (the random idle antics).
    /// Off keeps the pet — it still answers a boop and still reacts to a turn
    /// finishing or failing — but it never starts a performance by itself.
    @Published var petRandomEnabled: Bool = true
    @Published var petActivity: PetActivity = .tucked
    /// Cursor offset from the notch's centre in points, clamped by MouseTracker.
    /// Drives the pet's lean and which way it faces.
    ///
    /// Deliberately NOT @Published. MouseTracker writes it on every mouse move
    /// near the notch, which is exactly where the cursor is while the card
    /// expands, and publishing it re-rendered the entire notch (on every
    /// display) for each move, on top of the size animation's own frames: the
    /// expand and collapse stuttered whenever the pet was on. The only reader
    /// is PetStageView's TimelineView, which redraws every frame anyway and
    /// picks up the latest value without being told.
    var petCursorX: Double = 0
    /// The cursor is resting on the pet: hold it out and give it a heart.
    @Published var petPetting: Bool = false {
        didSet { if petPetting, !oldValue { petPettingSince = Date() } }
    }
    /// A finished task makes the pet celebrate — but only briefly, so a task
    /// that finished ten minutes ago doesn't leave it hopping forever.
    var petCelebrateUntil: Date = .distantPast
    /// The pet is startled until this instant (a turn died, or you said no).
    var petStartleUntil: Date = .distantPast
    var petActivityStart: Date = .distantPast
    var petActivityDuration: Double = 0
    /// Seconds the current activity spent frozen under the user's cursor.
    /// Subtracted from elapsed time so petting genuinely pauses the timeline.
    var petHeldSeconds: Double = 0
    var petPettingSince: Date?
    /// When the pet is next allowed to do something unprompted.
    var petNextActionAt: Date = .distantPast
    /// A boop interrupts whatever was happening; this is what to go back to.
    var petInterrupted: (activity: PetActivity, elapsed: Double)?
    /// Boops landed in quick succession. Enough of them and the pet backflips.
    var petBoopStreak = 0
    var petLastBoopAt: Date = .distantPast
    var petTimer: Timer?
    /// Demo mode: an activity was requested from the Demos menu, so it plays
    /// even while Claude is busy (the whole point is to watch it on demand).
    var petDemoing = false
    var petDemoQueue: [PetActivity] = []
    var petRNG = SeededRNG(seed: UInt64(Date().timeIntervalSince1970.bitPattern))
    // Require Touch ID / Face ID to confirm a dangerous command (instead of
    // press-and-hold). Defaults on when the Mac has biometrics. Persisted.
    @Published var requireTouchID: Bool = false
    /// Skip the Touch ID / hold gesture on destructive commands: their card
    /// gets a plain Allow. Off by default; switching it on always asks for the
    /// Mac owner's authentication (see `DestructiveGate`). Persisted.
    @Published var skipDestructiveConfirm: Bool = false
    /// Why the last attempt to switch it on did not go through, for Settings.
    /// Nil when it did, or when the user simply cancelled. Not persisted.
    @Published var skipDestructiveConfirmMessage: String?

    // Skills (Settings > Skills; AppState+Skills.swift). Scanned from disk on
    // demand, never persisted, except how often each one has run.
    @Published var skills: [SkillInfo] = []
    /// A page a `claudenotch://settings/<page>` link asked Settings to show.
    @Published var requestedSettingsPage: SettingsSection?
    @Published var skillTrash: [SkillTrash.Entry] = []
    @Published var skillOverridesUser: [String: SkillSettings.Visibility] = [:]
    /// Per project folder: the overrides in its `.claude/settings.local.json`.
    @Published var skillOverridesProject: [String: [String: SkillSettings.Visibility]] = [:]
    @Published var pluginEnabled: [String: Bool] = [:]
    @Published var pluginDescriptions: [String: String] = [:]
    @Published var skillsScanning = false
    @Published var skillsMessage: String?
    /// Claude Code's `idleCompaction` setting, as last read (absent means on).
    @Published var idleCompactionEnabled = true
    /// Runs seen through the hooks, by skill name. Persisted, capped.
    @Published var skillUsage: [String: SkillUse] = [:]
    /// Strict Mode: only a command SafeCommand calls harmless may be approved
    /// on your behalf by Auto-Approve or by a tool-wide rule. Off by default,
    /// because it trades clicks for certainty and that is a choice.
    @Published var strictMode: Bool = false

    // Mirror blocking permission cards to native macOS notifications so they're
    // actionable from the lock screen / another Space, and auto-respect Focus
    // (the OS suppresses banners during Do Not Disturb). Persisted; on by
    // default. The concrete bridge is wired in by AppDelegate at launch.
    @Published var mirrorToNotificationCenter: Bool = true
    @Published var completionNotificationsEnabled: Bool = false
    @Published var digestNotificationsEnabled: Bool = false
    // Exclude the notch window from screen captures (shares, recordings,
    // other apps' screenshots). The notch shows commands, file paths, and
    // code snippets — none of which belong in a Zoom call. Default on.
    @Published var hideFromScreenCapture: Bool = true
    // Append today's estimated spend to the menu bar icon. Off by default.
    @Published var showSpendInMenuBar: Bool = false
    // Show whether a session's tool calls run inside a sandbox. On by default:
    // "what is this agent allowed to do" is the question the notch exists to
    // answer, and the badge only appears for a session that IS sandboxed.
    @Published var showSandboxBadge: Bool = true
    // Whether claudenotch:// links do anything at all. On by default, because
    // the scheme is how Shortcuts, Raycast and Alfred drive the app, and its
    // one privileged verb now asks first. Off is for people who would rather
    // the surface did not exist on their machine.
    @Published var urlSchemeEnabled: Bool = true
    // Suggest compacting when a session's context passes half a window. On by
    // default: it is the habit that separates a long session that stays good
    // from one that degrades, and the app is the only thing that sees the
    // number before the user does.
    @Published var compactAdviceEnabled: Bool = true
    // Plan tier and the tightest limit, next to the menu-bar bell. Off by
    // default: it names the account's plan, which not everyone wants on screen.
    @Published var showPlanInMenuBar: Bool = false
    // What plan this Mac is signed into, read from Claude Code's own cache.
    // See AppState+Plan.
    @Published var plan: PlanReader.Snapshot?
    /// Codex's own usage windows, read from its rollouts. Separate from `plan`
    /// because it is a different account on a different billing system, and
    /// showing them in one list would imply they share a budget.
    @Published var codexLimits: CodexReader.CodexLimits?
    // Status-line updates seen this launch, and whether one has ever carried a
    // plan-limit percentage. Together with `plan.account` these tell an
    // ANTHROPIC_API_KEY session (no rate_limits, ever) apart from a
    // subscription that just has not reported yet. See isApiKeyBilling below
    // and AppState+Plan.
    @Published var statusLineUpdateCount: Int = 0
    @Published var everSawPlanLimitData: Bool = false
    /// The result of the last live API-key check, or nil before one has run.
    @Published var apiKeyCheckResult: APIKeyValidator.Result?
    @Published var apiKeyCheckInFlight: Bool = false
    weak var permissionMirror: PermissionMirroring?

    // Daily digest tracking — only shown once per day.
    @Published var lastDigestDate: String? = nil
    // Weekly digest tracking — ISO week key, shown once per week.
    @Published var lastWeeklyDigestDate: String? = nil

    // Which agent a folder dropped on the notch launches. Default Claude.
    @Published private(set) var dropStartsCodex: Bool = false
    func setDropStartsCodex(_ on: Bool) { dropStartsCodex = on; schedulePersist() }

    // Update-available notch card: shown once per discovered version, so the
    // daily poll doesn't re-card users who chose to ignore an update.
    var lastUpdateCardVersion: String? = nil

    // Version the user last ran — drives the one-time What's New card after
    // an update. Maintained per release alongside the changelog.
    var lastSeenVersion: String? = nil
    static let whatsNewHighlights =
        "The /add-dir chip now shows on the session in the header, not only the ones listed below it"

    /// Transient "live activity" card shown after an auto-approved action —
    /// shows WHAT changed, no buttons, auto-dismisses.
    @Published var autoInfo: PermissionRequest? = nil
    var autoInfoTimer: Timer?
    var lastAutoSoundAt: Date = .distantPast

    // Top inset of the screen the notch is rendering on. The window controller
    // updates this so the card's top padding matches the current display
    // (built-in notch ≈ 37pt; external display 0). Prevents a black gap at
    // the top of the card on external monitors.
    @Published var notchTopInset: CGFloat = NotchView.notchInset(on: NSScreen.main)

    // Live session info — populated from every hook payload.
    @Published var currentProject: String = ""        // basename of cwd
    @Published var currentCwd: String = ""
    // Which session the global mirror (lastClaudeResponse, claudeActionStatus,
    // etc.) currently reflects. Only this session may write the mirror, so a
    // background session's transcript poll — or a closed session whose poll is
    // still winding down — can't thrash the collapsed header every tick.
    /// The session the notch header is describing. Readable so the session LIST
    /// can avoid repeating what the header already says about it.
    var currentSessionId: String = ""
    @Published var lastActivity: String = ""          // "Bash: ls -la" etc.
    @Published var lastUserPrompt: String = ""
    @Published var recentProjects: [String] = []      // ordered, deduped cwds (newest first)
    // Project directories the user pinned to the top of the sessions list.
    @Published var pinnedProjects: Set<String> = []
    // User-given names/notes for sessions, keyed by session id.
    @Published var sessionNotes: [String: String] = [:]
    @Published var lastOriginatorBundleID: String? = nil
    @Published var lastHookAt: Date? = nil
    @Published var lastClaudeResponse: String = ""        // truncated for hover
    @Published var fullClaudeResponse: String = ""        // up to 8000 chars
    @Published var lastClaudeResponseAt: Date? = nil
    @Published var lastActivityAt: Date? = nil
    @Published var claudeActionStatus: String = "ready"
    // Global mirror of the current session's context + cost meter (for the
    // collapsed header). Per-session values live on each LiveSession.
    @Published var currentContextPercent: Double = 0
    @Published var currentContextTokens: Int = 0
    @Published var currentCostUSD: Double = 0
    @Published var currentModel: String = ""
    @Published var currentPermissionMode: String = ""
    // Newer release version when the update checker has found one, else nil.
    // Drives the in-app update banner in Settings. Transient (not persisted).
    @Published var availableUpdateVersion: String?

    /// Task-list progress for what the notch should show: the current session's
    /// counts, or, when there is no clear current session, whichever live
    /// session has the most tasks. (done, total); total 0 means "no task list".
    var currentTaskProgress: (done: Int, total: Int) {
        if !currentSessionId.isEmpty, let s = sessions[currentSessionId], s.taskTotal > 0 {
            return (s.taskDone, s.taskTotal)
        }
        if let s = sessions.values.filter({ $0.taskTotal > 0 }).max(by: { $0.taskTotal < $1.taskTotal }) {
            return (s.taskDone, s.taskTotal)
        }
        return (0, 0)
    }

    /// Strictly the current (top) session's task list, with no busiest fallback.
    /// The top task bar uses this so it never borrows a secondary session's
    /// list (which already shows its own bar in the list below).
    var currentSessionTaskProgress: (done: Int, total: Int) {
        guard !currentSessionId.isEmpty, let s = sessions[currentSessionId] else { return (0, 0) }
        return (s.taskDone, s.taskTotal)
    }

    /// The session shown at the top of the notch: the most-recently-active one
    /// (max lastHookAt), i.e. whatever is running right now. Rendering the top
    /// card from THIS single object keeps its model, context, cost, branch and
    /// effort coherent, instead of mixing the drifting global mirrors that get
    /// overwritten by whichever agent fired last (Codex model + Claude cost).
    var primarySession: LiveSession? {
        sessions.values.max { $0.lastHookAt < $1.lastHookAt }
    }

    /// The top (primary) session's task list.
    var primaryTaskProgress: (done: Int, total: Int) {
        guard let s = primarySession else { return (0, 0) }
        return (s.taskDone, s.taskTotal)
    }

    /// Lines this session has added/removed, from the current session (or the
    /// busiest live session when there is no clear current one). (0,0) means
    /// nothing changed yet or the status line hasn't reported it.
    var currentDiffStat: (added: Int, removed: Int) {
        if !currentSessionId.isEmpty, let s = sessions[currentSessionId], (s.linesAdded + s.linesRemoved) > 0 {
            return (s.linesAdded, s.linesRemoved)
        }
        if let s = sessions.values.max(by: { ($0.linesAdded + $0.linesRemoved) < ($1.linesAdded + $1.linesRemoved) }),
           (s.linesAdded + s.linesRemoved) > 0 {
            return (s.linesAdded, s.linesRemoved)
        }
        return (0, 0)
    }

    /// Lines added/removed across everything worked on today: archived sessions
    /// that started today plus every live session (which is, by definition,
    /// today's work). Drives the Usage "code churn today" tile.
    var churnToday: (added: Int, removed: Int) {
        let cal = Calendar.current
        var added = 0, removed = 0
        for r in sessionHistory where cal.isDateInToday(r.startedAt) && sessions[r.sessionKey] == nil {
            added += r.linesAdded ?? 0
            removed += r.linesRemoved ?? 0
        }
        for s in sessions.values {
            added += s.linesAdded
            removed += s.linesRemoved
        }
        return (added, removed)
    }

    /// Whether the current session's displayed cost is Claude Code's own
    /// reported figure (true) or the app's transcript estimate (false).
    var currentCostIsReported: Bool {
        guard !currentSessionId.isEmpty, let s = sessions[currentSessionId] else { return false }
        return s.reportedCostUSD > 0
    }

    // Cost budgets (USD, estimated from public pricing). 0 = off. Persisted.
    // sessionCostCap warns on any single session; dailyCostCap on today's total.
    @Published var sessionCostCap: Double = 0
    @Published var dailyCostCap: Double = 0
    // Status-bar caps for the rolling 5-hour and weekly usage bars, used in
    // `.estimatedCost` mode. Non-zero enables the bar.
    @Published var fiveHourCostCap: Double = 5.0
    @Published var weeklyCostCap: Double = 50.0
    // Codex budgets, in tokens. Codex publishes no token pricing, so a dollar
    // cap could only ever be a guess, while the token count is reported exactly
    // on every turn. 0 = off, like the dollar caps. Persisted.
    @Published var codexSessionTokenCap: Int = 0
    @Published var codexDailyTokenCap: Int = 0
    /// Codex tokens burned today, across every session. Read from the rollouts
    /// (see refreshCodexTokenSpend), not from a hook.
    @Published var codexTodayTokens: Int = 0
    // Which items appear in the bottom status bar (ordered, max 2). Persisted.
    @Published var statusBarItems: [StatusBarItem] = [.fiveHourLimit, .weeklyLimit]
    // Context-window denominator selection (Auto / 200K / 1M). Persisted.
    @Published var contextWindowMode: ContextWindowMode = .auto
    // Real plan-limit usage (0...1), fed by Claude Code's statusLine input via
    // the /statusline route. -1 = no data yet (so the UI can show "—").
    @Published var fiveHourLimitPercent: Double = -1
    @Published var weeklyLimitPercent: Double = -1
    /// When each limit window resets. Reported by Claude Code's status line; nil
    /// until one arrives (and for anyone not on a subscription plan).
    @Published var fiveHourResetAt: Date?
    @Published var weeklyResetAt: Date?
    /// Warn as a plan limit fills, so hitting it is not a surprise mid-task. On
    /// by default: this is protective and rare (it fires at most twice per window,
    /// at 80% and 95%), the kind of thing you want without opting in.
    /// Whether a finished task is judged against what the turn actually did.
    /// Off by default: it is an opinion about someone's work, and an opinion
    /// nobody asked for is noise. Opt in from Settings > Session.
    @Published var completionAuditEnabled: Bool = false

    func setCompletionAuditEnabled(_ on: Bool) {
        completionAuditEnabled = on
        schedulePersist()
    }

    @Published var rateLimitWarningsEnabled: Bool = true

    /// Whether to say so when a session's model drops a tier under it.
    @Published var modelChangeAlertsEnabled: Bool = true

    func setModelChangeAlertsEnabled(_ on: Bool) {
        modelChangeAlertsEnabled = on
        schedulePersist()
    }

    /// Commands already suggested in place of an MCP server, and whether each
    /// is installed. The presence answer is cached: it is a filesystem lookup
    /// on a path that does not change while the app runs.
    var cliOverMCPAdvised: Set<String> = []
    var cliPresenceCache: [String: Bool] = [:]

    /// Projects already told their instruction file is long or shouty.
    var instructionBloatAdvised: Set<String> = []

    /// Directories already flagged as having two sessions in them at once.
    var worktreeAdviceGiven: Set<String> = []
    static let worktreeAdviceCap = 32

    /// Whether to say so when a session runs the same tool call over and over.
    @Published var runawayAlertsEnabled: Bool = true

    func setRunawayAlertsEnabled(_ on: Bool) {
        runawayAlertsEnabled = on
        schedulePersist()
    }

    /// How many times each session has made each distinct tool call, keyed
    /// "sessionKey|signature". Payload-fed, so capped like the rest.
    var toolRepeatCounts: [String: Int] = [:]
    static let toolRepeatCountsCap = 512

    /// Tier drops already announced, as "sessionKey|From>To".
    ///
    /// A drop is detected by comparing against the model the session is
    /// currently on, so one fall can only be found once; by the next status
    /// line the session already reads Sonnet and there is nothing left to
    /// compare. What this set is actually for is flapping. A session bouncing
    /// between Opus and Sonnet around a cap boundary would otherwise raise a
    /// card on every bounce, so each transition is said once per session and
    /// then stays quiet. Capped like every other payload-fed collection here.
    var modelDriftAnnounced: Set<String> = []
    static let modelDriftAnnouncedCap = 64

    /// Language override for the notch's own text. Empty follows macOS. Lives
    /// in UserDefaults rather than the state snapshot because Localization
    /// reads it from outside the main actor, and publishing it here is what
    /// makes the open cards redraw the moment it changes.
    @Published var appLanguage: String = Localization.languageCode

    func setAppLanguage(_ code: String) {
        Localization.languageCode = code
        appLanguage = code
    }

    // Oldest reading of each limit window still worth extrapolating from,
    // together with the reset instant identifying the window it belongs to.
    // A projection must never be drawn across two different windows.
    var fiveHourAnchor: (sample: BurnRate.Sample, window: Date?)?
    var weeklyAnchor: (sample: BurnRate.Sample, window: Date?)?
    /// How long until each limit runs out at the current rate. Nil when there
    /// is nothing trustworthy to say, which is most of the time.
    @Published var fiveHourForecast: BurnRate.Forecast?
    @Published var weeklyForecast: BurnRate.Forecast?
    nonisolated static let rateLimitThresholds: [Double] = [0.80, 0.95]
    /// The highest threshold already warned for in the current window, keyed by
    /// that window's reset instant so a fresh window re-arms.
    var fiveHourWarned: (reset: Date?, level: Double) = (nil, 0)
    var weeklyWarned: (reset: Date?, level: Double) = (nil, 0)
    var spendWarned: (reset: Date?, level: Double) = (nil, 0)

    func setRateLimitWarningsEnabled(_ on: Bool) {
        rateLimitWarningsEnabled = on
        schedulePersist()
    }

    /// The threshold to warn at, or nil, for a given usage and what has already
    /// been warned this window. Pure so the arming rule is testable.
    nonisolated static func rateLimitWarning(pct: Double, alreadyWarned: Double) -> Double? {
        rateLimitThresholds.last { pct >= $0 && $0 > alreadyWarned }
    }

    func checkRateLimit(name: String, pct: Double, resetAt: Date?,
                                armed: inout (reset: Date?, level: Double)) {
        guard rateLimitWarningsEnabled else { return }
        // A new window (different reset instant) re-arms every threshold.
        if armed.reset != resetAt { armed = (resetAt, 0) }
        guard let level = Self.rateLimitWarning(pct: pct, alreadyWarned: armed.level) else { return }
        armed.level = level
        let left = resetAt.map { " · resets in \(ClaudeUsageReader.resetCountdown(until: $0))" } ?? ""
        enqueuePermission(PermissionRequest(
            kind: .notification,
            title: "\(Int(level * 100))% of your \(name) limit used",
            detail: "You are at \(Int(pct * 100))% of the \(name) plan limit\(left).",
            toolName: "RateLimit", source: "ClaudeNotch", cwd: currentCwd,
            originatorBundleID: nil, resolver: { _, _ in }))
    }

    /// When the limits above were last reported.
    ///
    /// They only arrive while a Claude session is actively redrawing its status
    /// line, so between sessions (and after the app restarts) the newest reading
    /// we have can be hours old. Showing an hours-old percentage as though it
    /// were current is how the notch ended up disagreeing with `/usage`, so the
    /// age is kept and shown.
    @Published var limitsUpdatedAt: Date?
    /// The Claude apps gateway spend limit, when the session runs behind one
    /// that sets it. nil for everyone else, and then nothing about it shows.
    @Published var gatewaySpend: GatewaySpend?
    // Hard-stop: when on, a tool request whose session/daily cap is already
    // exceeded is held for a decision (Deny / Allow once / Raise cap) instead
    // of being auto-allowed — even under an allow-rule or auto-approve. Off by
    // default (it actively blocks Claude). Persisted.
    @Published var enforceBudget: Bool = false
    // Today's total estimated cost across all sessions, pushed from EventServer.
    @Published var todayCostUSD: Double = 0
    // Rolling 5-hour and weekly cost totals, recomputed alongside todayCostUSD.
    @Published var fiveHourCostUSD: Double = 0
    @Published var weeklyCostUSD: Double = 0
    // Effort level read from ~/.claude/settings.json ("Auto", "Normal", "High", "Low").
    @Published var currentEffort: String = "Auto"
    // Debounce warnings so a meter that keeps updating doesn't re-alert. Levels
    // are 0 / 80 / 100; in-memory only (re-arming on restart is fine).
    var sessionWarnLevel: [String: Int] = [:]
    var dailyWarnLevel: Int = 0
    var dailyWarnDate: String = ""
    // Same debounce for the Codex token budget, tracked separately so a Claude
    // warning never silences a Codex one on the same day.
    var codexDailyWarnLevel: Int = 0
    var codexDailyWarnDate: String = ""
    /// Day the "you are on course to pass the cap" forecast last spoke. It says
    /// its piece once a day: it is a heads-up, and a heads-up repeated every
    /// time the total ticks up is just noise.
    var dailyForecastWarnDate: String = ""

    // Per-session live state. Keyed by session_id (or normalized cwd when a
    // hook didn't carry one). The global fields above stay as a mirror of the
    // most-recent session so existing UI keeps working unchanged.
    @Published var sessions: [String: LiveSession] = [:]
    let sessionsMax = 12
    // Instruction files per session. A big monorepo legitimately loads several;
    // past this it is a glob gone wide, and the payload is untrusted anyway.
    static let instructionFilesMax = 16
    // Files changed under a session by something other than the agent.
    static let externalChangesMax = 50

    @Published var composeText: String = ""
    @Published var isComposing: Bool = false
    @Published var composePurpose: ComposePurpose = .message
    @Published var composeTarget: String? = nil
    // Human label for what we're sending to (e.g. the session's project), shown
    // in the composer header. Set for replies; nil for a plain hotkey compose.
    @Published var composeContextLabel: String? = nil
    @Published var composeError: String? = nil
    // When set, "send" opens a NEW terminal in this project's folder running
    // `claude "<message>"`, instead of typing into the active terminal.
    @Published var composeProjectCwd: String? = nil
    @Published var isResponseDetailOpen: Bool = false
    // The reply currently shown in the detail view — set from either the global
    // last reply or a tapped session row, so the card can render whichever.
    @Published var detailResponseText: String = ""
    @Published var detailProject: String = ""
    @Published var isHistoryOpen: Bool = false

    // Click-to-expand history drawer (most recent first, ring-buffered).
    // 500 entries ≈ 100 KB of state.json — cheap enough to keep a real
    // scroll-back log instead of evaporating after a handful of decisions.
    @Published var history: [HistoryEntry] = []
    let historyMax = 500

    // Completed-session summaries (newest first, ring-buffered).
    @Published var sessionHistory: [SessionRecord] = []
    let sessionHistoryMax = 200
    var archivedSessionKeys: Set<String> = []

    // After this many seconds without a hook, drop the activity line.
    let activityStaleAfter: TimeInterval = 90
    // After this many seconds without a hook, also drop the project name
    // (the terminal is most likely closed).
    let projectStaleAfter: TimeInterval = 300
    var staleTimer: Timer?

    // Re-reads the plan cache. See AppState+Plan.
    var planTimer: Timer?

    // Debounced write to ~/.claudenotch/state.json — coalesces bursts of
    // mutations (e.g. many history appends in a row) into one disk write.
    var persistTimer: Timer?
    /// When the oldest un-written change must reach disk by, however many more
    /// mutations arrive before then. nil when nothing is pending.
    var persistDeadline: Date?

    init() {
        if let snapshot = Persistence.load() {
            self.history = snapshot.history
            // Sweep out the sessions the old archive rule let in: rows where
            // Claude never spent a token, never cost anything and never touched a
            // file. They are hook noise, not history, and they drag the project
            // stats around with them.
            self.sessionHistory = (snapshot.sessionHistory ?? []).filter(Self.isWorthKeeping)
            self.archivedSessionKeys = Set(self.sessionHistory.map(\.sessionKey))
            self.allowRules = snapshot.allowRules
            self.recentProjects = snapshot.recentProjects
            self.pinnedProjects = Set(snapshot.pinnedProjects ?? [])
            self.sessionNotes = snapshot.sessionNotes ?? [:]
            self.autoApprove = snapshot.autoApprove ?? false
            self.soundMuted = snapshot.soundMuted ?? false
            self.stats = snapshot.stats ?? UsageStats()
            self.alertSound = snapshot.alertSound ?? "Funk"
            self.perToolSounds = snapshot.perToolSounds ?? false
            self.ringUntilAnswered = snapshot.ringUntilAnswered ?? Self.ringUntilAnsweredDefault
            self.ringInterval = RingUntilAnswered.clamp(snapshot.ringInterval)
            self.completionAuditEnabled = snapshot.completionAuditEnabled ?? false
            self.repeatApprovals = snapshot.repeatApprovals ?? [:]
            self.soundPrefs = SoundPreferences(perTool: snapshot.perToolSoundMap ?? [:],
                                               perEvent: snapshot.eventSoundMap ?? [:])
            self.persistentNotchDisplay = snapshot.persistentNotchDisplay ?? false
            self.petEnabled = snapshot.petEnabled ?? true
            self.petRandomEnabled = snapshot.petRandomEnabled ?? true
            self.lastDigestDate = snapshot.lastDigestDate
            self.lastWeeklyDigestDate = snapshot.lastWeeklyDigestDate
            self.dropStartsCodex = snapshot.dropStartsCodex ?? false
            self.codexSessionTokenCap = snapshot.codexSessionTokenCap ?? 0
            self.codexDailyTokenCap = snapshot.codexDailyTokenCap ?? 0
            self.autoApproveScope = snapshot.autoApproveScope.flatMap(AutoApproveScope.init(rawValue:)) ?? .everything
            self.autoApproveDangerous = snapshot.autoApproveDangerous.flatMap(AutoApproveDangerous.init(rawValue:)) ?? .ask
            self.lastUpdateCardVersion = snapshot.lastUpdateCardVersion
            self.lastSeenVersion = snapshot.lastSeenVersion
            self.sessionCostCap = snapshot.sessionCostCap ?? 0
            self.dailyCostCap = snapshot.dailyCostCap ?? 0
            self.fiveHourCostCap = snapshot.fiveHourCostCap ?? 5.0
            self.weeklyCostCap = snapshot.weeklyCostCap ?? 50.0
            self.enforceBudget = snapshot.enforceBudget ?? false
            self.requireTouchID = snapshot.requireTouchID ?? BiometricAuth.isAvailable
            self.strictMode = snapshot.strictMode ?? false
            self.skipDestructiveConfirm = snapshot.skipDestructiveConfirm ?? false
            self.skillUsage = snapshot.skillUsage ?? [:]
            self.gateModelUpgrades = snapshot.gateModelUpgrades ?? false
            self.liveReplyPreview = snapshot.liveReplyPreview ?? false
            HookInstaller.liveReplyEnabled = self.liveReplyPreview
            self.mirrorToNotificationCenter = snapshot.mirrorToNotificationCenter ?? true
            self.completionNotificationsEnabled = snapshot.completionNotificationsEnabled ?? false
            self.digestNotificationsEnabled = snapshot.digestNotificationsEnabled ?? false
            self.hideFromScreenCapture = snapshot.hideFromScreenCapture ?? true
            self.showSpendInMenuBar = snapshot.showSpendInMenuBar ?? false
            self.showPlanInMenuBar = snapshot.showPlanInMenuBar ?? false
            self.showSandboxBadge = snapshot.showSandboxBadge ?? true
            self.urlSchemeEnabled = snapshot.urlSchemeEnabled ?? true
            self.compactAdviceEnabled = snapshot.compactAdviceEnabled ?? true
            self.statusBarItems = snapshot.statusBarItems?
                .compactMap(StatusBarItem.init) ?? [.fiveHourLimit, .weeklyLimit]
            self.contextWindowMode = snapshot.contextWindowMode.flatMap(ContextWindowMode.init) ?? .auto
            self.notchTitleMode = snapshot.notchTitleMode.flatMap(NotchTitleMode.init) ?? .claude
            self.customNotchTitle = snapshot.customNotchTitle ?? ""
            self.learnedContextWindows = snapshot.learnedContextWindows ?? [:]
            self.fiveHourLimitPercent = snapshot.fiveHourLimitPercent ?? -1
            self.weeklyLimitPercent = snapshot.weeklyLimitPercent ?? -1
            self.fiveHourResetAt = snapshot.fiveHourResetAt
            self.weeklyResetAt = snapshot.weeklyResetAt
            self.limitsUpdatedAt = snapshot.limitsUpdatedAt
            self.breakRemindersEnabled = snapshot.breakRemindersEnabled ?? false
            self.longRunAlertsEnabled = snapshot.longRunAlertsEnabled ?? false
            self.rateLimitWarningsEnabled = snapshot.rateLimitWarningsEnabled ?? true
        } else {
            self.requireTouchID = BiometricAuth.isAvailable
        }
        // Seed model and effort immediately from settings so Row 2 is visible
        // before the first hook fires, in both persistent and normal modes.
        let seededModel = ClaudeUsageReader.modelFromSettings()
        if !seededModel.isEmpty { self.currentModel = seededModel }
        self.currentEffort = EffortSettings.level(in: EffortSettings.load(), model: self.currentModel)

        // What's New: first launch on a new version shows the highlights once.
        // A nil lastSeenVersion means fresh install — onboarding covers that.
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        let previous = lastSeenVersion
        if !current.isEmpty, current != previous {
            lastSeenVersion = current
            schedulePersist()
            if let prev = previous, prev != current {
                // Delay so the notch window exists and the card animates in
                // instead of appearing mid-launch.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    self?.showWhatsNewCard(version: current)
                }
            }
        }
        startPetDriver()
    }

    // MARK: - Pet mode state (logic lives in AppState+Pet.swift)

    /// What PetEngine is allowed to know about the app right now.
    var petContext: PetEngine.Context {
        var ctx = PetEngine.Context()
        if case .idle = mode { ctx.isIdleMode = true } else { ctx.isIdleMode = false }
        ctx.isHovering = isHovering
        ctx.persistentDisplay = persistentNotchDisplay
        ctx.isWorking = isClaudeWorking && claudeActionStatus != "thinking"
        ctx.isThinking = claudeActionStatus == "thinking"
        ctx.justFinished = Date() < petCelebrateUntil
        ctx.justFailed = Date() < petStartleUntil
        ctx.secondsSinceActivity = lastHookAt.map { Date().timeIntervalSince($0) } ?? PetEngine.sleepAfter
        return ctx
    }

    /// The Spider-Pet's entrance music. Held as a property because a local NSSound
    /// is deallocated the instant the call returns, which cuts it off before a
    /// note plays. Respects the same mute as every other sound.
    var spiderSound: NSSound?

    /// True once Claude Code has reported the live effort for this session.
    var effortIsLive = false

    /// The context window Claude Code says it is measuring the current session
    /// against. 0 until a status line has been seen.
    @Published var currentContextWindow: Int = 0

    /// Windows reported by Claude Code, keyed by model id. Persisted, so a fresh
    /// session starts with the true window rather than an inference.
    // Cap on distinct models we'll remember a window for. Real installs see a
    // handful; the ceiling stops an untrusted model string from growing the
    // persisted map without bound.
    let learnedWindowsMax = 64
    @Published var learnedContextWindows: [String: Int] = [:]

    // MARK: - Git branch state (logic lives in AppState+Git.swift)

    // Branch per cwd, re-read at most every 15 s — the file is tiny but hooks
    // arrive every second for an active session.
    var branchCache: [String: (branch: String, readAt: Date)] = [:]

    // MARK: - Sandbox state (logic lives in AppState+Sandbox.swift)

    // Effective sandbox posture per "agent|cwd", re-read at most once a minute.
    // nil status is a cached answer too: "no settings file mentions sandboxing
    // here" is worth remembering, not worth re-deriving every hook.
    var sandboxCache: [String: (status: SandboxReader.Status?, readAt: Date)] = [:]

    // Projects already told about their CLAUDE.md. Keyed on the directory: the
    // answer belongs to the project, not to each session opened in it.
    var instructionAdviceGiven: Set<String> = []

    // Why the last "compact now" button did nothing, when it did nothing.
    @Published var compactActionError: String?

    // Sessions already warned about not waking up after their limit reset. One
    // warning per pause, not one per timer tick.
    var stalledLimitReported: Set<String> = []

    // MARK: - Managed policy (logic lives in AppState+Server.swift)

    // What an organisation has decided this machine's agents may do. Empty on a
    // personal Mac; on a company one it is the level above per-project rules.
    @Published var policy = PolicyLimits.Status(monitoringNotice: nil, denied: [], taints: [])
    // Announced once per notice, not once per launch: it is information, not an
    // alert, and a card on every start is how information becomes wallpaper.
    var announcedPolicyNotice: String?

    // MARK: - Hook server health (logic lives in AppState+Server.swift)

    // Whether the app is actually able to receive hooks. A failed bind used to
    // be a log line, which looks exactly like nothing happening.
    @Published var serverStatus: ServerStatus = .listening

    // MARK: - Agent budgets (logic lives in AppState+Git.swift)

    // How many subagents a session may run at once and how many WebSearch
    // calls it gets, as the settings file has them. Read rarely: it changes
    // when someone edits settings.json, not while a session runs.
    @Published var agentLimits = AgentBudgets.Limits()
    var agentLimitsReadAt: Date = .distantPast

    // MARK: - Config change state (logic lives in AppState+Config.swift)

    // Last time a ConfigChange card was shown, per source. Several sessions
    // report the same edit, and an editor can save twice; the file changed
    // once either way.
    var lastConfigCardAt: [String: Date] = [:]

    // Last sandbox violation shown, so a command retrying against the same
    // blocked host doesn't raise a card per attempt.
    var lastSandboxViolationKey: String = ""

    /// Hold a session's `/model` switch for approval when it moves to a more
    /// expensive family (sonnet to opus, say). Off by default, and only ever
    /// upgrades: a switch down, or one inside a family, is never held.
    ///
    /// Off by default because this is the only card the notch raises that
    /// interrupts something the user just did themselves in their own terminal.
    /// Worth having for anyone watching spend, wrong to impose on everyone.
    /// Persisted.
    @Published var gateModelUpgrades: Bool = false
    /// Show Claude's reply in the notch as it streams, through the
    /// MessageDisplay hook. Off by default and the hook is installed only while
    /// it is on: Claude Code waits on that hook for every batch of lines it
    /// renders, so it is the one hook whose cost the terminal can feel.
    /// Persisted.
    @Published var liveReplyPreview: Bool = false

    // Questions the user has put away without answering. They stay in
    // questionQueue, so the hook is still waiting and the card can come back;
    // they are just not what the notch draws. A plan with five questions and
    // four options each is taller than the screen, and reading the middle of it
    // was impossible without a way to get it out of the way first.
    //
    // Pruned against the queue in recompute(), so an id cannot outlive the
    // request it names.
    // @Published because the tab beside the notch is drawn from it. Minimizing
    // usually also changes `mode`, which would redraw anyway, but not always:
    // minimizing the last question when a permission card is already queued
    // leaves mode alone, and the tab would not appear until something else
    // happened to publish.
    @Published var collapsedQuestionIDs: Set<UUID> = []

    /// How Claude Code has been told to show clock times (timeFormat /
    /// timeZone, 2.1.257). Read off the main thread at launch and refreshed on
    /// ConfigChange, because settings files are exactly what that hook reports.
    @Published var clockPreference = ClockPreference.Settings()

    /// A formatter matching that preference, or nil when there is no opinion
    /// and the caller should keep its own. Rebuilt only when the preference
    /// changes: DateFormatter construction is not free and these are read
    /// while drawing.
    private(set) var clockFormatter: DateFormatter?

    /// Apply a freshly read preference, rebuilding the formatter only on a real
    /// change so a ConfigChange burst does not churn the UI.
    func applyClockPreference(_ next: ClockPreference.Settings) {
        guard next != clockPreference || (clockFormatter == nil && !next.isDefault) else { return }
        clockPreference = next
        clockFormatter = ClockPreference.timeFormatter(next)
    }

    /// Format a time of day the way the user asked Claude Code to, falling back
    /// to `fallback` when they have expressed no preference.
    func clockString(_ date: Date, fallback: DateFormatter) -> String {
        (clockFormatter ?? fallback).string(from: date)
    }

    // MARK: - Model switch state (logic lives in AppState+ModelSwitch.swift)

    // Last model switch announced, per session, so a switch reported twice
    // raises one card. Keyed by session id, holding the destination model and
    // when it was shown.
    var lastModelSwitch: [String: (to: String, at: Date)] = [:]
    var lastSandboxViolationAt: Date = .distantPast

    // MARK: - Session registry (logic lives in AppState+Sessions.swift)

    // Session ids seen in Claude Code's registry on the last poll. A session
    // that was in it and is not any more has exited — the one death signal the
    // app does not have to infer from silence.
    var registrySessionIds: Set<String> = []
    var registryTimer: Timer?

    // MARK: - Claude Code CLI updates (logic lives in AppState+CLIUpdate.swift)

    // Where the Claude Code install stands: which version is on disk, which is
    // published, and how this one updates. Not persisted — both halves are
    // cheap to re-read and stale on the next launch anyway.
    @Published var claudeCLI = ClaudeCLIUpdate.Status()
    @Published var cliUpdateChecking = false
    var cliUpdateTimer: Timer?
    // Set while an update the user launched is expected to land, so the app
    // re-checks until the installed version moves instead of leaving the card
    // asking for an update that already happened.
    var cliUpdateLaunchedAt: Date?
    var cliRecheckTimer: Timer?

    /// Open a file the agent edited, but never *launch* it. The path comes from
    /// a hook payload, so opening it with the default handler would run a crafted
    /// executable/script/app on a click. If the target is a bundle, has the
    /// execute bit, or carries a runnable extension, reveal it in Finder instead
    /// of opening it; ordinary source files open as before.
    /// Extensions whose default handler takes an action on a plain double-click
    /// rather than just displaying the file — so opening one the agent named is
    /// a launch, not a view. Bundles (.app/.workflow/.scptd) are caught
    /// separately by the is-directory check; this list is the non-bundle set.
    nonisolated static let riskyOpenExtensions: Set<String> = [
        "command", "sh", "bash", "zsh", "app", "pkg", "dmg",
        "scpt", "applescript", "workflow", "term", "terminal",
        "shortcut", "js", "jar", "run", "bin", "out", "action", "prefpane",
        // Data files whose default handler takes a dangerous action on open
        // (not caught by the execute-bit check): a config profile install, or a
        // link file that opens an arbitrary URL / custom-scheme handler.
        // .inetloc and .fileloc are the same kind of file as .webloc under
        // different extensions, and the one that has actually been used to run
        // commands: an internet-location file whose URL is a file:// or a
        // custom scheme, opened by its default handler without asking.
        "mobileconfig", "webloc", "inetloc", "fileloc", "url", "desktop",
    ]

    /// When the tool named in `lastActivity` started running. Nil when nothing
    /// is running. This is what lets the notch answer the question every long
    /// agent run raises: is it still doing something, and for how long?
    @Published var activityStartedAt: Date?

    // Statuses a session rests in once a turn ends — don't let late transcript
    // polling drag a finished session back into a pulsing "replying" state.
    static let terminalSessionStatuses: Set<String> = ["done", "last reply", "ready"]

    /// Drops hooks that arrive after their turn already ended — see TurnGate.
    var turnGate = TurnGate()

    /// Break reminders. Off by default: an unasked-for interruption is the thing
    /// people switch off first, and once it is off you lose every later one too.
    @Published var breakRemindersEnabled: Bool = false
    var focus = FocusTracker()

    /// Warn when a single tool call has been running a long time. Off by default,
    /// like every other unprompted nudge. This is the answer to the one thing the
    /// whole notch-app ecosystem keeps asking for — "is this long agent run stuck"
    /// — without your having to watch the notch: it fires once, past the
    /// threshold, and does not fire again until a NEW tool call goes long.
    @Published var longRunAlertsEnabled: Bool = false
    static let longRunThreshold: TimeInterval = 5 * 60
    /// The activityStartedAt we have already alerted for, so one stuck tool alerts
    /// once rather than every heartbeat.
    var longRunAlertedFor: Date?

    /// Background agents the Claude Code daemon is currently running.
    ///
    /// They already reach the app as sessions (their hooks fire like any other),
    /// but nothing distinguished them from a session you are sitting in front of,
    /// and a background agent is precisely the thing you are NOT looking at.
    @Published var backgroundAgents: [BackgroundAgent] = []

    /// Real 7-day spend per project working directory, read straight from the
    /// transcripts.
    ///
    /// The Projects tab used to add up the cost stored on its own archived
    /// session records, which is a different and much worse source: a record
    /// only carries a cost if the app happened to have a transcript path for
    /// that session, so most of them are zero, and the ones that aren't are
    /// whole-transcript lifetime totals rather than anything week-shaped. That
    /// is how the same project could read $227 on its card and $4 in the
    /// seven-day header above it. Both figures now come from the transcripts.
    @Published var weekCostByProject: [String: Double] = [:]

    /// Spend per calendar day (yyyy-MM-dd), same source. The daily bars used to
    /// be built from the session records, which only exist for sessions the app
    /// happened to be running for and archived — so a week of real work showed up
    /// as one tall bar today and six flat ones.
    @Published var weekCostByDay: [String: Double] = [:]

    /// One reused default ISO-8601 formatter. Building a DateFormatter isn't
    /// free and these export/log paths were each spinning up their own. Foundation
    /// documents its formatting methods as thread-safe, so a shared instance is
    /// fine; `nonisolated(unsafe)` because the type itself isn't Sendable.
    nonisolated(unsafe) static let iso8601 = ISO8601DateFormatter()

    let frontmost = FrontmostTracker()

    var thinkingLabel = "Working…"
    var thinkingExpiresAt: Date?
    var thinkingTask: Task<Void, Never>?

    /// After an interactive card resolves, hand keyboard focus back to the
    /// terminal so the user can keep typing without clicking. The notch panel
    /// grabbed key status to receive Enter/Esc; activating the terminal makes
    /// it key again and our panel resigns automatically. No-op while another
    /// interactive card is still queued.
    /// Set for one card-resolve when the resolver itself opens something (e.g.
    /// the drop chooser launches a terminal). Stops the notch from reactivating
    /// the previously-frontmost app, which could be a full-screen app on another
    /// Space and would yank the display there.
    var suppressReturnToApp = false

    /// The set of system sounds we offer in the picker. macOS ships these
    /// under /System/Library/Sounds.
    static let availableSounds = [
        "Funk", "Pop", "Tink", "Glass", "Submarine", "Hero", "Blow", "Bottle",
        "Frog", "Morse", "Ping", "Purr", "Sosumi"
    ]

    /// Picked in place of a sound to silence one event without muting the rest.
    static var silentSound: String { SoundPreferences.silent }

    /// What the pickers offer: silence first, then the system sounds.
    static let selectableSounds = [silentSound] + availableSounds

    // MARK: - Waiting-on-you re-alert state (logic lives in AppState+Alerts.swift)

    // One missed chime shouldn't cost 20 minutes: while a blocking card sits
    // unanswered, keep nudging every `reAlertAfter` — replay the sound, re-post
    // the native notification (same identifier, so it replaces rather than
    // stacks), and request user attention. Capped at `maxReAlerts` nudges per
    // request so it escalates without turning into an endless nag.
    static let reAlertAfter: TimeInterval = 180
    static let maxReAlerts = 3
    var reAlertTimer: Timer?
    // Per-request nudge bookkeeping: how many times nudged, and when last.
    var reAlertState: [UUID: (count: Int, lastAt: Date)] = [:]

    // Ring-until-answered (AppState+Sound.swift). The tick only exists while
    // the setting is on and a live card is waiting.
    var ringTimer: Timer?
    var lastRingAt: Date?
}
