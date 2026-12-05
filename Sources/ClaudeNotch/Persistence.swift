import Foundation

/// File-backed snapshot of the parts of AppState that should survive
/// quit/relaunch. Lives at `~/.claudenotch/state.json`, written atomically
/// after debounced bursts of mutations (see AppState.schedulePersist).
enum Persistence {
    struct Snapshot: Codable {
        var history: [HistoryEntry]
        var sessionHistory: [SessionRecord]? = nil
        var allowRules: Set<AllowRule>
        var recentProjects: [String]
        var autoApprove: Bool? = nil
        var soundMuted: Bool? = nil
        var stats: UsageStats? = nil
        var alertSound: String? = nil
        var perToolSounds: Bool? = nil
        var ringUntilAnswered: Bool? = nil
        var ringInterval: Double? = nil
        var perToolSoundMap: [String: String]? = nil
        var eventSoundMap: [String: String]? = nil
        var repeatApprovals: [String: Int]? = nil
        var persistentNotchDisplay: Bool? = nil
        var petEnabled: Bool? = nil
        var petRandomEnabled: Bool? = nil
        var completionAuditEnabled: Bool? = nil
        var lastDigestDate: String? = nil
        var lastUpdateCardVersion: String? = nil
        var lastSeenVersion: String? = nil
        var sessionCostCap: Double? = nil
        var dailyCostCap: Double? = nil
        var fiveHourCostCap: Double? = nil
        var weeklyCostCap: Double? = nil
        var requireTouchID: Bool? = nil
        var strictMode: Bool? = nil
        var skipDestructiveConfirm: Bool? = nil
        var skillUsage: [String: SkillUse]? = nil
        var gateModelUpgrades: Bool? = nil
        var liveReplyPreview: Bool? = nil
        var mirrorToNotificationCenter: Bool? = nil
        var completionNotificationsEnabled: Bool? = nil
        var digestNotificationsEnabled: Bool? = nil
        var hideFromScreenCapture: Bool? = nil
        var showSpendInMenuBar: Bool? = nil
        var showPlanInMenuBar: Bool? = nil
        var showSandboxBadge: Bool? = nil
        var urlSchemeEnabled: Bool? = nil
        var compactAdviceEnabled: Bool? = nil
        var enforceBudget: Bool? = nil
        var statusBarItems: [String]? = nil
        var contextWindowMode: String? = nil
        var notchTitleMode: String? = nil
        var customNotchTitle: String? = nil
        /// Context windows Claude Code reported, keyed by model id. Real data, not
        /// a guess — see AppState.noteStatusLine.
        var learnedContextWindows: [String: Int]? = nil
        /// The last plan-limit reading Claude Code gave us, and when. Persisted so
        /// a relaunch does not blank the limits (they only arrive while a session
        /// is redrawing its status line, which can be hours away).
        var fiveHourLimitPercent: Double? = nil
        var weeklyLimitPercent: Double? = nil
        var fiveHourResetAt: Date? = nil
        var weeklyResetAt: Date? = nil
        var limitsUpdatedAt: Date? = nil
        var breakRemindersEnabled: Bool? = nil
        var longRunAlertsEnabled: Bool? = nil
        var rateLimitWarningsEnabled: Bool? = nil
        /// Project directories the user pinned to the top of the sessions list.
        var pinnedProjects: [String]? = nil
        /// User-given names/notes for sessions, keyed by session id.
        var sessionNotes: [String: String]? = nil
        /// ISO week key of the last weekly digest shown.
        var lastWeeklyDigestDate: String? = nil
        /// Whether dropping a folder on the notch starts Codex instead of Claude.
        var dropStartsCodex: Bool? = nil
        /// Codex budgets, in tokens rather than dollars: gpt pricing is not
        /// published, so a dollar cap could only ever be invented.
        var codexSessionTokenCap: Int? = nil
        var codexDailyTokenCap: Int? = nil
        /// What Auto-Approve covers (AutoApproveScope raw value).
        var autoApproveScope: String? = nil
        /// What Auto-Approve does with destructive commands (AutoApproveDangerous).
        var autoApproveDangerous: String? = nil
    }

    static let storeURL: URL = {
        let dir = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claudenotch", isDirectory: true)
        // 0700 dir: the snapshot holds prompts, project paths, session notes,
        // and cost figures. On a shared Mac there is no reason for other local
        // users to read it. Matches DebugLog (0700) and CrashReporter (0600).
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent("state.json")
    }()

    /// Load the persisted snapshot, or nil on first launch / parse failure.
    /// A failed read is silent — we'd rather start fresh than crash.
    static func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: storeURL) else { return nil }
        return decode(data)
    }

    /// Write the snapshot, or say why it could not be written.
    ///
    /// Both steps used to swallow their error. That is the worst possible
    /// failure for this file: encoding throws on a non-finite Double, so one
    /// stray NaN in a cost or a percentage would stop EVERY later save, for
    /// good, with no symptom except settings quietly forgetting themselves.
    /// Nothing on screen changes, so it reads as "the update wiped my
    /// settings" rather than as a bug with a cause.
    static func save(_ snapshot: Snapshot) {
        guard let data = encode(snapshot) else {
            DebugLog.append("persist", "snapshot could not be encoded")
            NSLog("ClaudeNotch: could not encode state.json — settings will not persist")
            return
        }
        do {
            try data.write(to: storeURL, options: .atomic)
        } catch {
            DebugLog.append("persist", "write failed: \(error)")
            NSLog("ClaudeNotch: could not write state.json — \(error.localizedDescription)")
            return
        }
        // 0600: the file holds sensitive session data. Enforced on every write
        // because .atomic replaces the inode (a fresh temp file that would
        // otherwise land at the umask default), and to tighten dirs/files that
        // predate this hardening.
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storeURL.path)
        try? fm.setAttributes([.posixPermissions: 0o700],
                              ofItemAtPath: storeURL.deletingLastPathComponent().path)
    }

    /// Serialize a snapshot with the on-disk conventions (iso8601 dates, sorted
    /// keys). Split from `save` so the round-trip is testable off the fixed path.
    static func encode(_ snapshot: Snapshot) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        // JSON has no way to write a NaN or an infinity, so by default the
        // encoder throws on one and the whole snapshot is lost — every setting,
        // because one cost or percentage divided by zero somewhere. These are
        // costs and percentages; a single unusable number is worth far less
        // than the rest of the file, so it is written as text and read back
        // below rather than taking everything with it.
        encoder.nonConformingFloatEncodingStrategy =
            .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try? encoder.encode(snapshot)
    }

    /// Inverse of `encode`. Returns nil only when the top-level JSON is
    /// unparseable; individual bad fields degrade to defaults via `init(from:)`.
    static func decode(_ data: Data) -> Snapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.nonConformingFloatDecodingStrategy =
            .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try? decoder.decode(Snapshot.self, from: data)
    }
}

// Decode each field independently so a single unreadable section (e.g. a
// history schema change) degrades gracefully instead of throwing away the
// whole snapshot — which previously dropped all usage stats on every update
// that added a field. Defined in an extension to keep the memberwise init that
// persistNow() uses.
extension Persistence.Snapshot {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            history: (try? c.decode([HistoryEntry].self, forKey: .history)) ?? [],
            sessionHistory: try? c.decode([SessionRecord].self, forKey: .sessionHistory),
            allowRules: (try? c.decode(Set<AllowRule>.self, forKey: .allowRules)) ?? [],
            recentProjects: (try? c.decode([String].self, forKey: .recentProjects)) ?? [],
            autoApprove: try? c.decode(Bool.self, forKey: .autoApprove),
            soundMuted: try? c.decode(Bool.self, forKey: .soundMuted),
            stats: try? c.decode(UsageStats.self, forKey: .stats),
            alertSound: try? c.decode(String.self, forKey: .alertSound),
            perToolSounds: try? c.decode(Bool.self, forKey: .perToolSounds),
            ringUntilAnswered: try? c.decode(Bool.self, forKey: .ringUntilAnswered),
            ringInterval: try? c.decode(Double.self, forKey: .ringInterval),
            perToolSoundMap: try? c.decode([String: String].self, forKey: .perToolSoundMap),
            eventSoundMap: try? c.decode([String: String].self, forKey: .eventSoundMap),
            repeatApprovals: try? c.decode([String: Int].self, forKey: .repeatApprovals),
            persistentNotchDisplay: try? c.decode(Bool.self, forKey: .persistentNotchDisplay),
            petEnabled: try? c.decode(Bool.self, forKey: .petEnabled),
            petRandomEnabled: try? c.decode(Bool.self, forKey: .petRandomEnabled),
            completionAuditEnabled: try? c.decode(Bool.self, forKey: .completionAuditEnabled),
            lastDigestDate: try? c.decode(String.self, forKey: .lastDigestDate),
            lastUpdateCardVersion: try? c.decode(String.self, forKey: .lastUpdateCardVersion),
            lastSeenVersion: try? c.decode(String.self, forKey: .lastSeenVersion),
            sessionCostCap: try? c.decode(Double.self, forKey: .sessionCostCap),
            dailyCostCap: try? c.decode(Double.self, forKey: .dailyCostCap),
            fiveHourCostCap: try? c.decode(Double.self, forKey: .fiveHourCostCap),
            weeklyCostCap: try? c.decode(Double.self, forKey: .weeklyCostCap),
            requireTouchID: try? c.decode(Bool.self, forKey: .requireTouchID),
            strictMode: try? c.decode(Bool.self, forKey: .strictMode),
            skipDestructiveConfirm: try? c.decode(Bool.self, forKey: .skipDestructiveConfirm),
            skillUsage: try? c.decode([String: SkillUse].self, forKey: .skillUsage),
            gateModelUpgrades: try? c.decode(Bool.self, forKey: .gateModelUpgrades),
            liveReplyPreview: try? c.decode(Bool.self, forKey: .liveReplyPreview),
            mirrorToNotificationCenter: try? c.decode(Bool.self, forKey: .mirrorToNotificationCenter),
            completionNotificationsEnabled: try? c.decode(Bool.self, forKey: .completionNotificationsEnabled),
            digestNotificationsEnabled: try? c.decode(Bool.self, forKey: .digestNotificationsEnabled),
            hideFromScreenCapture: try? c.decode(Bool.self, forKey: .hideFromScreenCapture),
            showSpendInMenuBar: try? c.decode(Bool.self, forKey: .showSpendInMenuBar),
            showPlanInMenuBar: try? c.decode(Bool.self, forKey: .showPlanInMenuBar),
            showSandboxBadge: try? c.decode(Bool.self, forKey: .showSandboxBadge),
            urlSchemeEnabled: try? c.decode(Bool.self, forKey: .urlSchemeEnabled),
            compactAdviceEnabled: try? c.decode(Bool.self, forKey: .compactAdviceEnabled),
            enforceBudget: try? c.decode(Bool.self, forKey: .enforceBudget),
            statusBarItems: try? c.decode([String].self, forKey: .statusBarItems),
            contextWindowMode: try? c.decode(String.self, forKey: .contextWindowMode),
            notchTitleMode: try? c.decode(String.self, forKey: .notchTitleMode),
            customNotchTitle: try? c.decode(String.self, forKey: .customNotchTitle),
            learnedContextWindows: try? c.decode([String: Int].self, forKey: .learnedContextWindows),
            fiveHourLimitPercent: try? c.decode(Double.self, forKey: .fiveHourLimitPercent),
            weeklyLimitPercent: try? c.decode(Double.self, forKey: .weeklyLimitPercent),
            fiveHourResetAt: try? c.decode(Date.self, forKey: .fiveHourResetAt),
            weeklyResetAt: try? c.decode(Date.self, forKey: .weeklyResetAt),
            limitsUpdatedAt: try? c.decode(Date.self, forKey: .limitsUpdatedAt),
            breakRemindersEnabled: try? c.decode(Bool.self, forKey: .breakRemindersEnabled),
            longRunAlertsEnabled: try? c.decode(Bool.self, forKey: .longRunAlertsEnabled),
            rateLimitWarningsEnabled: try? c.decode(Bool.self, forKey: .rateLimitWarningsEnabled),
            pinnedProjects: try? c.decode([String].self, forKey: .pinnedProjects),
            sessionNotes: try? c.decode([String: String].self, forKey: .sessionNotes),
            lastWeeklyDigestDate: try? c.decode(String.self, forKey: .lastWeeklyDigestDate),
            dropStartsCodex: try? c.decode(Bool.self, forKey: .dropStartsCodex),
            codexSessionTokenCap: try? c.decode(Int.self, forKey: .codexSessionTokenCap),
            codexDailyTokenCap: try? c.decode(Int.self, forKey: .codexDailyTokenCap),
            autoApproveScope: try? c.decode(String.self, forKey: .autoApproveScope),
            autoApproveDangerous: try? c.decode(String.self, forKey: .autoApproveDangerous)
        )
    }
}
