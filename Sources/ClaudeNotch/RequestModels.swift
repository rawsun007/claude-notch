import Foundation
import AppKit

// The things the notch asks you about: permissions, questions, allow rules, and completed tasks.

struct AllowRule: Hashable, Codable, Identifiable {
    let tool: String
    let commandRegex: String?

    var id: String { "\(tool)\u{0001}\(commandRegex ?? "")" }

    func matches(_ req: PermissionRequest) -> Bool {
        guard tool == req.toolName else { return false }
        guard let pattern = commandRegex, !pattern.isEmpty else { return true }
        guard let re = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(req.detail.startIndex..<req.detail.endIndex, in: req.detail)
        return re.firstMatch(in: req.detail, range: range) != nil
    }

    /// Human-readable label for menus / status lines.
    var displayLabel: String {
        guard let pattern = commandRegex, !pattern.isEmpty else { return tool }
        // Short, friendly form for the common "exact command" case (where
        // pattern is an anchored regex-escape of a literal).
        if pattern.hasPrefix("^") && pattern.hasSuffix("$") {
            let unescaped = pattern
                .replacingOccurrences(of: #"\Q"#, with: "")
                .replacingOccurrences(of: #"\E"#, with: "")
                .dropFirst().dropLast()
            let inner = String(unescaped)
            if inner.count <= 60 {
                return "\(tool): `\(inner)`"
            }
        }
        return "\(tool) matching /\(pattern)/"
    }

    /// The literal command this rule was learned from, when it was learned from
    /// one. Nil for a tool-wide rule and for a hand-written pattern.
    ///
    /// The app only ever writes two shapes (see `alwaysAllow` in
    /// AppState+Queues): no pattern at all, or an anchored escape of one exact
    /// command. This unwraps the second back into what the user actually
    /// approved, which is what an editor and an export both need to show.
    /// Recovered by undoing the escaping and then checking the result
    /// re-escapes to exactly what we hold. That round-trip is what makes this
    /// safe: a hand-written pattern that merely looks literal will fail it and
    /// be reported as the regex it is, rather than being shown as a command
    /// that would behave differently.
    var literalCommand: String? {
        guard let pattern = commandRegex,
              pattern.hasPrefix("^"), pattern.hasSuffix("$"), pattern.count > 2 else { return nil }
        let inner = String(pattern.dropFirst().dropLast())
        var unescaped = ""
        var escaping = false
        for ch in inner {
            if escaping { unescaped.append(ch); escaping = false }
            else if ch == "\\" { escaping = true }
            else { unescaped.append(ch) }
        }
        guard !escaping else { return nil }
        guard NSRegularExpression.escapedPattern(for: unescaped) == inner else { return nil }
        return unescaped
    }

    /// Build the anchored-literal form the app uses for "always allow exactly
    /// this command", so the editor and the permission card agree on the shape.
    static func exactCommand(tool: String, command: String) -> AllowRule {
        AllowRule(tool: tool,
                  commandRegex: "^\(NSRegularExpression.escapedPattern(for: command))$")
    }

    /// This rule as a Claude Code permission string, or nil when it cannot be
    /// expressed as one.
    ///
    /// Claude Code's `permissions.allow` takes `Tool` or `Tool(argument)`. A
    /// tool-wide rule and an exact command both map cleanly; an arbitrary regex
    /// does not, and guessing would hand Claude Code a rule that means
    /// something different from the one in the notch.
    var claudePermission: String? {
        guard commandRegex?.isEmpty == false else { return tool }
        guard let literal = literalCommand else { return nil }
        // A permission argument is terminated by the closing paren, so a
        // command containing one cannot be round-tripped.
        guard !literal.contains(")") else { return nil }
        return "\(Self.exportTool(for: tool))(\(literal))"
    }

    /// Tools whose `Tool(path)` permission form Claude Code deprecated in
    /// 2.1.210, and what it says to write instead. Claude Code prints a startup
    /// warning for every one of these it finds in settings.json — so an export
    /// that emitted them would hand the user a file that nags them on every
    /// launch, in the name of a rule the app told them to add.
    ///
    /// File-write permission is checked under `Edit` now, and pattern matching
    /// under `Read`, so these are the same permission spelled the current way,
    /// not an approximation.
    static let deprecatedArgumentTools: [String: String] = [
        "Write": "Edit",
        "NotebookEdit": "Edit",
        "Glob": "Read",
    ]

    /// The tool name to export an ARGUMENT rule under. Only the `Tool(path)`
    /// form was deprecated: a bare `Write` rule is still current, and rewriting
    /// it to `Edit` would widen a rule the user never widened.
    static func exportTool(for tool: String) -> String {
        deprecatedArgumentTools[tool] ?? tool
    }

    /// True when exporting this rule renames its tool. The UI says so rather
    /// than quietly handing over a rule that reads differently from the one in
    /// the list.
    var exportRenamesTool: Bool {
        commandRegex?.isEmpty == false
            && Self.deprecatedArgumentTools[tool] != nil
            && claudePermission != nil   // a rule that is left out is not renamed
    }
}

struct AskOption: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let description: String
}

struct AskQuestion: Identifiable, Equatable {
    let id = UUID()
    let header: String          // short tag, e.g. "Approach"
    let text: String            // full question
    let multiSelect: Bool
    let options: [AskOption]
    /// Whether the card offers a free-text row. True for an agent's question,
    /// where any answer is worth passing back; false for the app's own
    /// questions, whose options are the only answers it can act on (typing a
    /// third agent name into "Claude Code or Codex?" just cancels the drop).
    var allowsCustomAnswer: Bool = true
}

final class QuestionRequest: Identifiable, Equatable {
    let id = UUID()
    let questions: [AskQuestion]
    let source: String
    let cwd: String
    /// Injectable so a test can build a card that is already past its window.
    /// Every real caller takes the default; without it the expiry rules below
    /// can only ever be tested on the side that says "not yet".
    let receivedAt: Date
    let originatorBundleID: String?
    /// The MCP elicitation this card is asking on behalf of, if it is one.
    /// Empty for Claude's own AskUserQuestion. An elicitation can be resolved
    /// somewhere other than this card — cancelled, or answered in the terminal
    /// after our hook timed out — and ElicitationResult reports that by id.
    let elicitationId: String
    /// A sign-in page an MCP server wants the user to visit (URL-mode
    /// elicitation). The card offers to open it; nil for every other question.
    let link: URL?
    let resolver: ([[String]]?) -> Void   // nil = cancel; otherwise one [labels] per question

    /// When the hook waiting on this card gives up.
    ///
    /// Claude Code holds the tool call open while the card is up, and the
    /// installed hook entry allows 290s. The server lets go at 285s and answers
    /// "no opinion", which makes Claude Code ask the question in the terminal
    /// instead, or in the VS Code extension, or in a cloud session. From that
    /// moment this card is a ghost: tapping Send still runs the resolver,
    /// PendingAnswer has already answered and discards the second answer, and
    /// nothing reaches the session. The card has to know that, because silently
    /// eating an answer is worse than admitting it arrived too late.
    var expiresAt: Date { receivedAt.addingTimeInterval(EventServer.decisionWindow) }

    /// Has the session stopped listening to this card?
    var hasExpired: Bool { Date() >= expiresAt }

    /// Seconds until it expires, floored at zero.
    var secondsLeft: TimeInterval { max(0, expiresAt.timeIntervalSinceNow) }

    init(questions: [AskQuestion], source: String, cwd: String,
         originatorBundleID: String? = nil, elicitationId: String = "",
         link: URL? = nil, receivedAt: Date = Date(),
         resolver: @escaping ([[String]]?) -> Void) {
        self.questions = questions
        self.source = source
        self.cwd = cwd
        self.receivedAt = receivedAt
        self.originatorBundleID = originatorBundleID
        self.elicitationId = elicitationId
        self.link = link
        self.resolver = resolver
    }

    static func == (lhs: QuestionRequest, rhs: QuestionRequest) -> Bool {
        lhs.id == rhs.id
    }
}

enum PermissionDecision: String {
    case allow, deny, ask
}

/// What kind of "always allow" rule to install when the user picks Allow.
/// `.none` = one-shot; `.tool` = the old tool-wide rule; `.exactCommand`
/// = the same tool + literal command string.
enum AllowScope {
    case none, tool, exactCommand
}

/// What the composer is for. `.message` types into a terminal / opens Claude;
/// `.denyReason` reuses the same editor to deny a held permission with a note
/// that's fed back to Claude (so it knows what to do instead).
enum ComposePurpose: Equatable {
    case message
    case denyReason(PermissionRequest)
    /// A message for a background agent (`claude --bg`), which has no
    /// terminal to type into. Sent with `claude --resume <id> "message"`.
    case backgroundReply(sessionId: String, cwd: String)
}

/// Set on a request that the budget hard-stop is holding back: the relevant
/// cap is already exceeded and enforcement is on, so the card forces a decision
/// (Deny / Allow once / Raise cap) instead of letting it auto-allow.
struct BudgetBlock: Equatable {
    /// What the numbers are counted in. Claude work is priced in dollars from
    /// published rates; Codex publishes no token pricing, so a Codex budget is
    /// kept in the only unit that can be measured rather than guessed.
    enum Unit: Equatable { case usd, tokens }

    let scope: String    // "session" or "daily"
    let cost: Double
    let cap: Double
    var unit: Unit = .usd
    var pct: Int { cap > 0 ? Int((cost / cap * 100).rounded()) : 0 }

    /// An amount in this block's unit, ready to show.
    func amount(_ v: Double) -> String {
        switch unit {
        case .usd:    return ClaudeUsageReader.fmtMoney(v)
        case .tokens: return "\(BudgetBlock.tokens(v)) tokens"
        }
    }

    /// Compact token count: 1.2M, 350.0K, 900.
    static func tokens(_ v: Double) -> String {
        let n = Int(v.rounded())
        if n >= 1_000_000 { return String(format: "%.1fM", v / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fK", v / 1_000) }
        return "\(n)"
    }
}

final class PermissionRequest: Identifiable, Equatable {
    enum Kind: Equatable {
        case toolUse                // blocking — must resolve to allow/deny/ask
        case notification           // non-blocking — just a visibility ping
    }

    let id = UUID()
    let kind: Kind
    let title: String         // e.g. "Run shell command"
    let detail: String        // e.g. the command string
    let toolName: String      // e.g. "Bash"
    let source: String        // e.g. "Claude Code"
    let cwd: String
    /// Injectable for the same reason as on QuestionRequest: without it nothing
    /// can build a card that is already past its window, so the expired state
    /// could only ever be reached by waiting five minutes for a real one. That
    /// is how an unclickable Dismiss button shipped.
    let receivedAt: Date
    let originatorBundleID: String?   // app that was frontmost when request came in
    let preview: ToolPreview?         // Edit diff / Write head / MultiEdit summary

    /// When the hook waiting on this card gives up, for the reasons written out
    /// on QuestionRequest.expiresAt. A blocking permission card has exactly the
    /// same problem: after the window closes Claude Code asks in the terminal,
    /// and Allow pressed here afterwards is discarded in silence.
    ///
    /// Only meaningful for `.toolUse`. A `.notification` card is not blocking
    /// anything, so it never goes stale.
    var expiresAt: Date { receivedAt.addingTimeInterval(cliDeadline ?? EventServer.decisionWindow) }

    /// Set when Claude Code itself gives up on this prompt sooner than the
    /// notch's window: a dangerous `rm` in auto or bypass mode, which the CLI
    /// denies on its own after `DangerousRmTimeout.window`. The card counts
    /// that down and, when it runs out, says the CLI denied it.
    var cliDeadline: TimeInterval? = nil

    /// The MCP server behind this call, when it is an MCP tool. Only set from
    /// a real hook payload.
    var mcpServer: McpServerInfo? = nil

    /// `AnsweredElsewhere.signature` of the tool input this card asks about.
    var inputSignature: String? = nil

    /// Has the session stopped listening to this card?
    var hasExpired: Bool { kind == .toolUse && Date() >= expiresAt }

    /// Seconds until it expires, floored at zero.
    var secondsLeft: TimeInterval { max(0, expiresAt.timeIntervalSinceNow) }
    /// What a recursive rm in this command would delete, ready to show.
    var deleteLines: [String] = []
    let dangerReasons: [String]       // empty unless command matched a danger pattern
    // `reason` is an optional note (used for "deny with a reason"): the hook
    // forwards it to Claude as the permissionDecisionReason so it knows what to
    // do instead. nil for plain allow/deny/ask.
    let resolver: (PermissionDecision, String?) -> Void

    // For "group similar prompts": when the next request matches this one, we
    // replace the queue item with a new one whose resolver fires both callbacks.
    var groupCount: Int = 1
    var originalDetail: String? = nil   // captured the first time we group
    // Non-nil when the budget hard-stop is holding this request (cap exceeded
    // + enforcement on). Drives the budget framing + Raise-cap button.
    var budgetBlock: BudgetBlock? = nil
    // Set when this card reports an action auto mode DENIED, and why (the
    // `reason` on the PermissionDenied hook). nil on every other card,
    // including the auto-ALLOWED one, which is the other half of the same
    // surface: both are actions decided without you, and only one of them was
    // visible before.
    var autoDenialReason: String? = nil

    init(kind: Kind, title: String, detail: String, toolName: String, source: String, cwd: String, originatorBundleID: String? = nil, preview: ToolPreview? = nil, dangerReasons: [String] = [], receivedAt: Date = Date(), resolver: @escaping (PermissionDecision, String?) -> Void) {
        self.receivedAt = receivedAt
        self.kind = kind
        self.title = title
        self.detail = detail
        self.toolName = toolName
        self.source = source
        self.cwd = cwd
        self.originatorBundleID = originatorBundleID
        self.preview = preview
        self.dangerReasons = dangerReasons
        self.resolver = resolver
    }

    var isDangerous: Bool { !dangerReasons.isEmpty }

    static func == (lhs: PermissionRequest, rhs: PermissionRequest) -> Bool {
        lhs.id == rhs.id
    }
}

/// Bridge for mirroring blocking permission cards to native notifications.
/// AppState only knows this interface; the concrete UserNotifications wiring
/// lives in NotificationBridge so AppState stays UI-framework-light.
struct DailySpendSummary {
    var costUSD: Double
    var sessionCount: Int
    var topProject: String
    var totalTokens: Int
}

@MainActor protocol PermissionMirroring: AnyObject {
    func mirror(_ req: PermissionRequest)
    func withdraw(_ id: UUID)
    func withdrawAll()
    func sendCompletion(project: String, snippet: String, agentName: String,
                        cwd: String, originatorBundleID: String?)
    func sendDigest(_ summary: DailySpendSummary)
}

final class CompletedTask: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let detail: String
    let source: String
    let cwd: String
    let receivedAt = Date()
    let originatorBundleID: String?
    /// Who to name as having finished: the agent that ran the turn, or the
    /// user's custom notch title. Carried on the task so the native banner
    /// says the same thing the card does.
    let entityName: String
    /// Whether the turn did what its closing message said it did. `.silent`
    /// for the ordinary case, which is most of them.
    var audit: CompletionAudit.Verdict = .silent

    init(title: String, detail: String, source: String, cwd: String,
         originatorBundleID: String? = nil, entityName: String = "Claude") {
        self.title = title
        self.detail = detail
        self.source = source
        self.cwd = cwd
        self.originatorBundleID = originatorBundleID
        self.entityName = entityName
    }

    static func == (lhs: CompletedTask, rhs: CompletedTask) -> Bool {
        lhs.id == rhs.id
    }
}

/// What the first segment of the notch title shows. `.claude` is the default
/// "Claude"; `.project` tracks the active project name; `.custom` is a
/// user-typed label.
