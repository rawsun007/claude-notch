import Foundation

// The value types behind a session: tool previews, the live session, and the archived record.

// MARK: - Tool preview & danger flagging

/// A small unified-diff hunk: the lines being replaced and the lines that
/// replace them. Truncated to ~10 lines each at construction.
struct DiffHunk: Equatable {
    let oldLines: [String]
    let newLines: [String]
    let truncatedOld: Bool
    let truncatedNew: Bool
}

/// Optional structured preview attached to a PermissionRequest. Renders
/// inside the permission card so the user can see what's about to happen
/// instead of just the file path.
enum ToolPreview: Equatable {
    case diff(DiffHunk)
    case multiDiff(count: Int, first: DiffHunk)
    case write(head: String, totalLines: Int)
}

// MARK: - Live sessions

/// One live Claude Code session, keyed by its `session_id` (or, when a hook
/// didn't carry one, by its normalized cwd). Lets the notch show several
/// concurrent sessions at once instead of collapsing them onto one global
/// "current" set of fields.
struct LiveSession: Identifiable, Equatable {
    // session_id, or normalized cwd when absent. Mutable only because a
    // cwd-keyed session that changes directory has to be re-filed under its new
    // key; a session with a real session_id never changes id.
    var id: String
    var cwd: String
    var project: String            // basename of cwd
    // The folder the session was started in. `cwd` follows the shell, so it ends
    // up in subfolders and in other repos, and none of those are the project the
    // session belongs to. Nil until a hook has said where the session is; empty
    // when it is known to have started somewhere we have not seen yet.
    var projectRoot: String? = nil
    var status: String             // same vocabulary as claudeActionStatus
    var activity: String           // last "Bash: ls" style line
    var lastResponse: String       // snippet for the row
    var fullResponse: String       // full reply text for the detail view
    var originatorBundleID: String?
    var lastHookAt: Date
    // When this session first appeared. Stable for the session's lifetime, so
    // the notch can order rows by it without them reshuffling every time a hook
    // bumps `lastHookAt` (which happens every second for an active session).
    var createdAt: Date
    // Time this session was actually in use: the sum of gaps between its hooks,
    // leaving out any gap longer than `SessionRecord.idleGap` (the terminal was
    // left open, the laptop slept). Wall-clock since `createdAt` is not a
    // duration anyone means: a session resumed now and then over two weeks
    // read as "280h".
    var activeSeconds: TimeInterval = 0
    // How much of `activeSeconds` has already been written to the history
    // record, so re-archiving the same session (every Stop) adds only the new
    // part instead of counting earlier turns again.
    var archivedActiveSeconds: TimeInterval = 0
    // Task progress for the current task list. Tracked as sets (keyed by task
    // id) so duplicate Created/Completed events dedup themselves. In-memory
    // only — sessions aren't persisted, so no Codable concern.
    var createdTaskIds: Set<String> = []
    var completedTaskIds: Set<String> = []
    // TodoWrite checklist counts (the to-do list shown in the terminal). Sent
    // whole on every TodoWrite call, so these are just the latest snapshot.
    // Preferred over the TaskCreate/Update sets when present, because that is
    // the list most sessions actually use.
    var todoTotal: Int = 0
    var todoDone: Int = 0
    // Live subagent count: incremented on SubagentStart, decremented on SubagentStop.
    // Stays > 0 while any agent is still running, so the badge survives tool-activity
    // updates that would otherwise overwrite a plain activity-label approach.
    var runningAgentCount: Int = 0
    // The most agents this session has had running at once, and whether it has
    // been refused one. A session that hits the concurrency cap stops
    // delegating and carries on alone, which from the outside looks like it
    // decided not to bother.
    var peakAgentCount: Int = 0
    var agentCapHit: Bool = false
    // WebSearch calls this session has made, and whether it has been refused
    // one. The budget is per session and is spent for good.
    var webSearchCount: Int = 0
    var webSearchCapHit: Bool = false
    var toolCallCount: Int = 0

    // How much this session changed, and whether it ever checked itself. An
    // agent stops when the work looks done, so a session that edited a lot and
    // ran nothing that could fail is unverified rather than finished.
    var editCount: Int = 0
    var ranVerification: Bool = false
    var verificationAdvised: Bool = false

    // Whether this session has already been told how much ran unprompted.
    var autoModeReviewed: Bool = false

    // Files that changed on disk while this session was running, which this
    // session did not change. Usually you editing in another window, a branch
    // switch, or a build. Ordered, unique, capped: the paths are payload-fed.
    var externallyChangedFiles: [String] = []

    // Instruction files this session has loaded: CLAUDE.md, imported memory,
    // whatever a glob pulled in. What is shaping the agent is as much a part of
    // "what may this thing do" as its permissions are, and nothing showed it.
    // Capped and de-duplicated: the paths arrive on hook payloads.
    var instructionFiles: [String] = []

    // The strongest compaction advice already given for this session, so
    // crossing a threshold twice says nothing and crossing the next one still
    // does. Reset when the session compacts, because then it is a new window.
    var compactAdviceGiven: String = ""

    // Set while a session is stopped on a usage limit. Claude Code waits for
    // the reset and continues by itself, so this is a pause rather than an end,
    // and the moment it picks up again is the moment the user wants to hear
    // about: they left the machine precisely because of this.
    var limitPausedAt: Date? = nil
    var limitResumesAt: Date? = nil

    // The tool that failed last and how many times in a row. A session going
    // in circles is invisible otherwise: the status line says "Running
    // command" whether the command works or not.
    var failingTool: String = ""
    var consecutiveFailures: Int = 0

    // Whether this session has ever reported a task or a checklist at all.
    // Distinguishes "no tasks in this piece of work" from "this model has no
    // task tools", which look identical from an empty meter.
    var everReportedTask: Bool = false

    // Read from Claude Code's own task directory rather than from hooks. The
    // hooks describe what happened while this app was listening; the directory
    // describes what is true, which is what a resumed session needs.
    var storeTaskTotal: Int = 0
    var storeTaskDone: Int = 0
    var storeTaskBlocked: Int = 0

    // Disk first: it survives restarts and cannot count a deleted task. The
    // hook-fed numbers stay as the fallback for a session whose directory has
    // not been written yet.
    var taskTotal: Int {
        if storeTaskTotal > 0 { return storeTaskTotal }
        return todoTotal > 0 ? todoTotal : createdTaskIds.count
    }
    var taskDone: Int {
        if storeTaskTotal > 0 { return storeTaskDone }
        return todoTotal > 0 ? todoDone : completedTaskIds.count
    }

    // Claude Code's own cost for this session, and the code it has changed.
    //
    // `sessionCostUSD` below is an ESTIMATE the app computes from the transcript
    // at public per-token prices. This is the figure Claude Code itself reports.
    // Where it exists it wins: an estimate is what you use when you cannot have
    // the real number, and here we can.
    var reportedCostUSD: Double = 0
    var linesAdded: Int = 0
    var linesRemoved: Int = 0

    /// What to show. The reported cost if Claude Code gave us one, else our own.
    var displayCostUSD: Double { reportedCostUSD > 0 ? reportedCostUSD : sessionCostUSD }

    // Live context + cost meter, parsed from this session's transcript usage.
    var contextPercent: Double = 0   // 0...1 of the context window in use now
    var contextTokens: Int = 0       // raw input-side tokens (for re-deriving % on override)
    // The window Claude Code reported for this session (0 = never reported, so
    // the app has to infer it). Only the status line carries this.
    var contextWindow: Int = 0
    var sessionCostUSD: Double = 0   // cumulative estimated cost so far
    // Cumulative tokens this session has burned, as the agent reports them.
    // Only Codex fills this in: it publishes no token pricing, so tokens are
    // the only honest unit to budget a Codex session in. 0 = not reported.
    var totalTokens: Int = 0
    // Directories granted to this session after it started, via /add-dir. The
    // session's own cwd is not in here — this is only what was added on top of
    // it, because the point is what widened, not what it began with. Capped:
    // the paths arrive on a hook payload.
    var addedDirectories: [String] = []
    var model: String = ""           // most recent model id (e.g. claude-opus-4-8)
    /// Prompt-cache state, from the status line. Default is "nothing reported",
    /// which every session is in until its first API response.
    var promptCache = PromptCacheState()
    /// The reply streaming right now (MessageDisplay, opt-in): its tail, the
    /// message it belongs to, and when the last batch arrived.
    /// "2 images", for the prompt this session is working on. Replaced by
    /// every new prompt. See PromptAttachments.
    var promptAttachments: String = ""
    var liveReply: String = ""
    var liveReplyMessageId: String = ""
    var liveReplyAt: Date? = nil
    var isCompacting: Bool = false   // true between PreCompact and the next event
    /// The compaction under way started while the session was not working:
    /// Claude Code's idle compaction (CLI 2.1.299), not a full window.
    var compactingWhileIdle: Bool = false
    // Claude Code permission mode from hook payloads (default / plan /
    // acceptEdits / auto / dontAsk / bypassPermissions). Non-default modes get
    // a badge in the notch so a bypass session is never invisible.
    var permissionMode: String = ""
    // Session title: what `/rename` set. Comes from the SessionStart hook, and
    // from the status line thereafter (a session can be renamed at any point).
    var title: String = ""
    // How this session began, as SessionStart reported it: "startup",
    // "resume", "clear", "compact", or "fork". Empty when no SessionStart hook
    // described it (a session the registry found, or one started before the
    // app was). Claude Code only distinguishes a fork from a resume since
    // 2.1.214, so read it through `supports(.forkSource)` rather than raw.
    var startSource: String = ""
    // Git worktree this session is in, when it is in a linked one. Two sessions
    // in the same repo are otherwise identical in the list.
    var worktree: String = ""
    // The background agent this session IS, if it is one (`claude --bg`). A
    // background agent has no terminal, so the row has to say so and offer to
    // attach — otherwise it looks exactly like a session you are sitting in.
    var backgroundAgentId: String = ""
    var backgroundIntent: String = ""
    // True while a background agent is BLOCKED waiting for you. This is the worst
    // case the app knows about: it is stuck, and it has no terminal to be stuck
    // in front of, so nothing else on the machine will tell you.
    var agentNeedsInput: Bool = false
    // The open PR for this session's branch, resolved by Claude Code (the app
    // would otherwise have to shell out to `gh` to know it exists).
    var prNumber: Int = 0
    var prURL: String = ""
    var prState: String = ""     // approved / pending / changes_requested / draft
    // Files Claude edited or wrote this session (ordered, unique, newest
    // last, capped). Drives the "N files" chip + Files Touched menu.
    var touchedFiles: [String] = []
    // Checked-out git branch of cwd (read from .git/HEAD, cached). Empty when
    // not a repo.
    var gitBranch: String = ""
    // Whether this session's tool calls run inside a sandbox, and how tight it
    // is. Read from the agent's settings files for this cwd (see
    // SandboxReader), not from a hook payload — no hook carries it. nil means
    // nothing in the settings mentions sandboxing, which is not the same as
    // "off", so the notch shows no badge rather than guessing.
    var sandbox: SandboxReader.Status? = nil
    // How many things the sandbox has refused this session (network or file
    // access denied). Only ever non-zero for a sandboxed session, and it is
    // what turns "there is a fence" into "the fence is being hit".
    var sandboxViolations: Int = 0
    // From Claude Code's own registry of running sessions (SessionRegistry),
    // not from any hook. The CLI version matters because the notch shows facts
    // that need a minimum one, and the pid is what turns "this session has
    // been quiet" into "this session is gone".
    var cliVersion: String = ""
    var pid: Int32 = 0
    /// The registry has seen this session's process alive. While true, the
    /// staleness timer leaves the row alone: a session you are sitting in,
    /// thinking about what to type, is quiet for the same reason a dead one is.
    var isRegistryLive: Bool = false

    // What THIS turn did, for CompletionAudit. Separate from touchedFiles,
    // which accumulates across the whole session: the audit asks whether the
    // reply that just landed is backed by the work that just happened, so a
    // file edited twenty minutes ago is not evidence. Reset on each new prompt.
    var turnFilesEdited: Int = 0
    /// Any Bash run this turn. Not proof that work happened, but it means
    /// "nothing changed" cannot be proven either, so the audit stays quiet.
    var turnRanCommand: Bool = false
    var turnRanTests: Bool = false
    /// Nil when nothing ran or the outcome could not be read. Only ever set to
    /// true on an explicit failure signal, never inferred from silence.
    var turnTestFailed: Bool? = nil

    var hasMeter: Bool { contextPercent > 0 || sessionCostUSD > 0 }

    /// Whether this session's CLI is new enough to produce what `feature`
    /// displays. The version comes from Claude Code's own session registry; a
    /// session it has not described answers yes (see CLIVersion).
    func supports(_ feature: CLIVersion.Feature) -> Bool {
        CLIVersion.supports(feature, version: cliVersion)
    }
}

// MARK: - History

/// One row in the click-to-expand history drawer. Captured at resolve time
/// so the user can scroll back through what's been happening.
struct HistoryEntry: Identifiable, Equatable, Codable {
    var id: UUID = UUID()
    let timestamp: Date
    let kind: Kind
    let toolName: String
    let title: String
    let detail: String
    let project: String
    let outcome: Outcome

    /// A copy with any credential in its text replaced.
    ///
    /// A history entry is the most persistent copy of a command the app keeps:
    /// it goes into `state.json` and stays for five hundred entries, and it is
    /// what the CSV and JSON exports are built from. Redacting it on the way in
    /// covers the drawer, the settings page, the file and every export at once,
    /// rather than at four render sites that can each be forgotten.
    func redacted() -> HistoryEntry {
        HistoryEntry(id: id, timestamp: timestamp, kind: kind, toolName: toolName,
                     title: SecretRedactor.redact(title),
                     detail: SecretRedactor.redact(detail),
                     project: project, outcome: outcome)
    }

    enum Kind: String, Equatable, Codable {
        case permission, question, notification, completed
    }
    enum Outcome: Equatable, Codable {
        case allowed, denied, dismissed, answered(count: Int), info, dangerous
    }
}

/// Per-session summary archived when a session ends (Stop / SessionEnd / stale).
/// Persisted so the history panel survives app restarts.
struct SessionRecord: Identifiable, Codable {
    var id: UUID = UUID()
    let sessionKey: String   // session_id or normalized cwd
    let project: String
    let cwd: String
    let startedAt: Date
    var endedAt: Date?
    var contextTokens: Int = 0
    var costUSD: Double = 0
    var toolCallCount: Int = 0
    var model: String = ""
    // Optional so snapshots written before these existed still decode (a
    // non-optional new key would make the whole history array fail to decode).
    var linesAdded: Int? = nil
    var linesRemoved: Int? = nil
    // A one-line human summary of what the session was about — the session's
    // /rename title if it has one, else the first line of its last reply. This
    // is what makes the history searchable and scannable ("what did I do in
    // project X last week") instead of a wall of cost figures.
    var summary: String? = nil
    var filesTouched: Int? = nil
    var gitBranch: String? = nil
    var agent: String? = nil   // "claude" / "codex", inferred from the model

    // Active time, accumulated across every stretch this session was live (see
    // LiveSession.activeSeconds). Optional so older snapshots still decode;
    // those have only start and end.
    var activeSeconds: Double? = nil

    /// Wall-clock from first hook to last archive, idle time included.
    var duration: TimeInterval? { endedAt.map { $0.timeIntervalSince(startedAt) } }

    /// What the history shows as "how long": active time when we have it. A
    /// record from before active time was tracked falls back to wall-clock,
    /// but only when that is short enough to be believable; past
    /// `legacyWallClockCap` it is a session left open, and showing nothing
    /// beats showing "280h".
    var displayDuration: TimeInterval? {
        if let a = activeSeconds { return a >= 1 ? a : nil }
        guard let d = duration, d <= Self.legacyWallClockCap else { return nil }
        return d
    }

    /// A gap between two hooks longer than this is idle, not work. Five
    /// minutes covers a long build or a slow model reply (the status line
    /// keeps ticking through both) without counting a lunch break.
    static let idleGap: TimeInterval = 5 * 60
    static let legacyWallClockCap: TimeInterval = 12 * 3600

    /// How much of the gap since the previous hook counts as active time.
    static func activeIncrement(gap: TimeInterval) -> TimeInterval {
        (gap > 0 && gap <= idleGap) ? gap : 0
    }
}

/// Aggregate, all-time usage counters — accumulated locally and persisted to
/// state.json. No event-by-event log beyond `history`; just running totals so
/// the Insights menu can show "what ClaudeNotch has done for you".
