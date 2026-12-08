import Foundation

/// A card whose question was answered somewhere else.
///
/// Remote Control lets a phone answer a prompt, and the terminal still can.
/// Either way Claude Code carries on, and the notch's card for the same call
/// used to sit there for the rest of its window with Allow and Deny buttons
/// that no longer did anything. The tool's own PostToolUse (or its failure)
/// is the proof the prompt is over, so that is what takes the card down.
///
/// PermissionRequest hooks carry no `tool_use_id`, so the match is the tool
/// name plus its exact input. Two parallel calls with the same name but
/// different arguments, the case that matters, stay apart.
enum AnsweredElsewhere {

    /// The input as one stable string: sorted keys, so the same arguments
    /// compare equal whichever order the two payloads listed them in.
    nonisolated static func signature(_ input: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(input),
              let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Whether a finished call is the one a card is waiting on. An empty
    /// signature never matches: "could not read the input" is not evidence.
    nonisolated static func matches(cardTool: String, cardSignature: String?,
                                    ranTool: String, ranSignature: String) -> Bool {
        guard let cardSignature, !cardSignature.isEmpty, !ranSignature.isEmpty else { return false }
        return cardTool == ranTool && cardSignature == ranSignature
    }
}

extension AppState {
    /// A tool call just finished (or failed). Take down any card still
    /// waiting on that very call: its prompt was answered somewhere else.
    ///
    /// Quiet on purpose. The user did not touch the notch, so no sound, no
    /// announcement and no keyboard hand-back; the history line says what
    /// happened. The hook connection gets a plain "ask", which Claude Code
    /// has already moved past.
    func retireAnsweredElsewhere(toolName: String, input: [String: Any]) {
        let ran = AnsweredElsewhere.signature(input)
        let hits = permissionQueue.filter {
            $0.kind == .toolUse && AnsweredElsewhere.matches(
                cardTool: $0.toolName, cardSignature: $0.inputSignature,
                ranTool: toolName, ranSignature: ran)
        }
        guard !hits.isEmpty else { return }
        for req in hits {
            permissionQueue.removeAll { $0.id == req.id }
            permissionMirror?.withdraw(req.id)
            req.resolver(.ask, nil)
            appendHistory(HistoryEntry(
                timestamp: Date(),
                kind: .permission,
                toolName: req.toolName,
                title: req.title,
                detail: "\(req.detail)  (answered elsewhere)",
                project: (req.cwd as NSString).lastPathComponent,
                outcome: .dismissed))
        }
        recompute()
    }
}
