import Foundation

/// "Claude is waiting for your input" while nothing is waiting on you.
///
/// Claude Code sends `idle_prompt` about a minute after a reply if you have not
/// typed. Until 2.1.339 it also sent one while a background subagent was
/// still waiting on its own command or monitor, which is the opposite of
/// waiting for you: the card said Claude needed you and there was nothing to
/// do. A newer CLI no longer sends it; this keeps an older one quiet too.
enum IdleNotice {
    nonisolated static func shouldSuppress(notificationType: String?, runningAgents: Int) -> Bool {
        notificationType == "idle_prompt" && runningAgents > 0
    }
}
