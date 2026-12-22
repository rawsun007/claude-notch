import Foundation

/// `disableAllHooks`: the Claude Code setting that silences every hook, ours
/// included. Nothing reaches the notch while it is on, and that looks exactly
/// like a quiet afternoon, so the app has to read the setting to know.
///
/// From Claude Code 2.1.353 the value in user settings wins over a project's
/// `.claude/settings.json`, so turning it on once there silences every project.
enum HooksSwitch {
    /// Whose settings turned the hooks off. Only the first is ours to undo.
    enum Source: Equatable { case user, organization }

    static let key = "disableAllHooks"

    /// Whether a settings file turns the hooks off. Only a real `true` counts.
    nonisolated static func isOff(in data: Data?) -> Bool {
        guard let data, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return false }
        return root[key] as? Bool == true
    }

    /// The organization is named first: with both on, removing the user's own
    /// would change nothing.
    nonisolated static func source(user: Data?, managed: Data?) -> Source? {
        if isOff(in: managed) { return .organization }
        return isOff(in: user) ? .user : nil
    }

    nonisolated static func current(userPath: String = SkillSettings.userSettingsPath,
                                    managedPath: String = SandboxReader.managedSettingsPath) -> Source? {
        source(user: FileManager.default.contents(atPath: userPath),
               managed: FileManager.default.contents(atPath: managedPath))
    }
}
