import Foundation

/// The effort level a new session will start at, from the user's settings.
///
/// Only a stand-in until the status line reports the running session's own
/// level. Claude Code saves `/effort` per model, under `modelSettings`, since
/// 2.1.251. The older top-level `effortLevel` in the user's file is ignored
/// for Opus, Sonnet and Haiku 5.5, Fable 5.2 and everything newer, so reading
/// it alone showed a level the session was not at.
enum EffortSettings {
    /// Shown when the settings do not say.
    static let unknown = "Auto"

    /// The user's settings file. Cheap, but call it off the main thread.
    nonisolated static func load(path: String = SkillSettings.userSettingsPath) -> Data? {
        FileManager.default.contents(atPath: path)
    }

    /// The level for a model id, capitalised for display. An alias such as
    /// "opus" has no version, so it cannot be matched to a saved level: that
    /// is "Auto", not the level saved for whichever Opus came before.
    static func level(in data: Data?, model: String) -> String {
        guard let data, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return unknown }

        // The environment variable outranks every settings key.
        if let env = root["env"] as? [String: Any], let v = env["CLAUDE_CODE_EFFORT_LEVEL"] as? String,
           !v.isEmpty, v.lowercased() != "auto" { return display(v) }

        let id = canonical(model)
        guard let version = ClaudeUsageReader.modelVersion(id) else { return unknown }

        if let saved = root["modelSettings"] as? [String: Any] {
            for (name, raw) in saved where canonical(name) == id {
                if let v = (raw as? [String: Any])?["effortLevel"] as? String, !v.isEmpty { return display(v) }
            }
        }
        let perModelFrom = ["opus", "sonnet", "haiku"].contains(where: id.contains) ? 5.5 : 5.2
        guard version >= perModelFrom else { return legacy(root) }
        // 2.1.354: Opus and Sonnet 5.6 start at medium, and a level saved for
        // 5.5 does not carry over.
        if version >= 5.6, id.contains("opus") || id.contains("sonnet") { return display("medium") }
        return unknown
    }

    /// The top-level keys older models still follow.
    private static func legacy(_ root: [String: Any]) -> String {
        if let v = (root["effort"] as? String) ?? (root["effortLevel"] as? String), !v.isEmpty { return display(v) }
        if let thinking = root["thinking"] as? [String: Any] {
            if let budget = thinking["budget_tokens"] as? Int {
                return budget <= 0 ? "Low" : budget >= 8000 ? "High" : "Normal"
            }
            if thinking["type"] as? String == "disabled" { return "Low" }
        }
        return unknown
    }

    /// `claude-opus-5-6` out of a provider's id, a dated one, or one with `[1m]`.
    static func canonical(_ model: String) -> String {
        let m = model.lowercased()
        guard let r = m.range(of: #"claude-[a-z]+-\d+(-\d{1,2}(?!\d))?"#, options: .regularExpression) else { return m }
        return String(m[r])
    }

    private static func display(_ level: String) -> String {
        level.prefix(1).uppercased() + level.dropFirst()
    }
}
