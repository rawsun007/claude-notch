import Foundation

/// One extra sentence for a card whose window closed.
///
/// Since Claude Code 2.1.339 its own permission prompts and questions wait
/// while the terminal holds an unsent message. A card that has gone stale sends
/// you there to answer, and a prompt that seems to ignore every key is usually
/// just that: the draft has to be sent, cleared or stashed (Ctrl+S) first.
enum ExpiredHint {
    nonisolated static var unsentDraft: String {
        L("If the terminal will not take your answer, send, clear or stash (Ctrl+S) the unsent message there first.",
          comment: "Added to the banner on a stale card: Claude Code's prompts wait while the terminal has an unsent message")
    }
}
