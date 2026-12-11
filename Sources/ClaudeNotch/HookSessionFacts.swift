import Foundation

/// What tool, permission and Stop hooks say about their session since Claude
/// Code 2.1.345: the `model` and `context_window.context_window_size`.
///
/// Until then both came only from the status line, so a session that never
/// ran one (a status line of someone else's, or none) had no model and no
/// context window on its card until a transcript turned up. The window is
/// Claude Code's own figure, so it is better than the guess made from the
/// model name.
///
/// Untrusted input: a payload value is read defensively, capped, and a window
/// outside a believable range is dropped rather than shown.
struct HookSessionFacts: Equatable {
    var model: String?
    var contextWindow: Int?

    nonisolated static let maxModelLength = 128
    /// Tokens. Nothing real is smaller than a few thousand or bigger than this.
    nonisolated static let windowRange = 1_000...10_000_000

    nonisolated static func parse(_ payload: [String: Any]) -> HookSessionFacts {
        var facts = HookSessionFacts()
        if let raw = payload["model"] as? String {
            // Trim before capping, so the cap counts what is kept.
            let m = String(String(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
                .map(Character.init)).trimmingCharacters(in: .whitespaces)
                .prefix(maxModelLength))
            if !m.isEmpty { facts.model = m }
        }
        if let ctx = payload["context_window"] as? [String: Any] {
            let w: Int?
            if let i = ctx["context_window_size"] as? Int { w = i }
            else if let d = ctx["context_window_size"] as? Double, d.isFinite { w = Int(d) }
            else { w = nil }
            if let w, windowRange.contains(w) { facts.contextWindow = w }
        }
        return facts
    }

    var isEmpty: Bool { model == nil && contextWindow == nil }
}

extension AppState {
    /// Apply a hook's session facts. The model only fills a gap: the status
    /// line and SessionStart spell it their own way, and two spellings of the
    /// same model must not read as a switch. The window always wins, because
    /// it is Claude Code reporting its own number.
    func noteHookSessionFacts(sessionId: String, cwd: String, _ facts: HookSessionFacts) {
        guard !facts.isEmpty, !sessionId.isEmpty else { return }
        upsertSession(id: sessionId, cwd: cwd) { s in
            if s.model.isEmpty, let m = facts.model { s.model = m }
            if let w = facts.contextWindow { s.contextWindow = w }
        }
        let isCurrent = currentSessionId.isEmpty || sessionId == currentSessionId
        guard isCurrent else { return }
        if currentModel.isEmpty, let m = facts.model { currentModel = m }
        if let w = facts.contextWindow { currentContextWindow = w }
    }
}
