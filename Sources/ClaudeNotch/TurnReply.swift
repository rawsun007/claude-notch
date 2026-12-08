import Foundation

/// Claude's closing message for the turn that just ended, from transcript lines.
///
/// A turn can end with no text at all (the last thing it did was a tool call,
/// or it was stopped). Reading "the last assistant text anywhere" then hands
/// back the PREVIOUS turn's reply, and the completed card announces a result
/// that is not this one. Claude Code had the same flaw in the Stop hook's
/// `last_assistant_message` and fixed it in 2.1.339. Walking back from the end
/// we stop at the prompt that started the turn: past it, nothing is this
/// turn's.
enum TurnReply {

    /// `lines` are raw transcript lines, oldest first.
    nonisolated static func lastText(inLines lines: [Substring]) -> String? {
        for raw in lines.reversed() {
            guard let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let inner = (obj["message"] as? [String: Any]) ?? obj
            let role = (inner["role"] as? String) ?? (obj["type"] as? String) ?? ""

            if role == "user" {
                if startsTurn(obj: obj, inner: inner) { return nil }
                continue
            }
            guard role == "assistant" else { continue }

            if let text = inner["content"] as? String, !text.isEmpty { return text }
            if let blocks = inner["content"] as? [[String: Any]] {
                let texts = blocks.compactMap { b -> String? in
                    if let t = b["text"] as? String, !t.isEmpty { return t }
                    return nil
                }
                if !texts.isEmpty { return texts.joined(separator: "\n\n") }
            }
        }
        return nil
    }

    /// Claude Code records a Stop-key press as a user line. It ends a turn
    /// rather than starting one, so a reply written before it is still this
    /// turn's.
    nonisolated private static let interrupted = "[Request interrupted by user"

    /// A user line that is somebody typing, as opposed to a tool result coming
    /// back (which sits in the middle of a turn) or a system-injected note.
    nonisolated private static func startsTurn(obj: [String: Any], inner: [String: Any]) -> Bool {
        if (obj["isMeta"] as? Bool) == true { return false }
        if let text = inner["content"] as? String { return !text.isEmpty && !text.hasPrefix(interrupted) }
        guard let blocks = inner["content"] as? [[String: Any]] else { return false }
        return blocks.contains {
            ($0["type"] as? String) == "text" && !(($0["text"] as? String) ?? "").hasPrefix(interrupted)
        }
    }
}
