import Foundation

/// The one-click fix for `SandboxReader.hookHostBlocked`: put our loopback
/// host into `sandbox.network.allowedDomains` in the user's settings.json.
///
/// Merges into the file and keeps every other key. A file that is there but
/// does not parse is never overwritten, the same promise SkillSettings makes.
enum SandboxHookFix {

    /// The settings JSON with the hook host added to the allowed domains.
    /// Already listed is a no-op. Throws on JSON that is not an object.
    nonisolated static func allowingHook(in data: Data?) throws -> Data {
        var root: [String: Any] = [:]
        if let data, !data.isEmpty {
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw SkillSettings.WriteError.unreadable("settings")
            }
            root = obj
        }
        var sandbox = (root["sandbox"] as? [String: Any]) ?? [:]
        var network = (sandbox["network"] as? [String: Any]) ?? [:]
        var domains = (network["allowedDomains"] as? [Any])?.compactMap { $0 as? String } ?? []
        if !domains.contains(SandboxReader.hookHost) { domains.append(SandboxReader.hookHost) }
        network["allowedDomains"] = domains
        sandbox["network"] = network
        root["sandbox"] = sandbox
        return try JSONSerialization.data(withJSONObject: root,
                                          options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Apply it to ~/.claude/settings.json.
    static func apply(path: String = SkillSettings.userSettingsPath) throws {
        let url = URL(fileURLWithPath: path)
        let current = try? Data(contentsOf: url)
        let updated = try allowingHook(in: current)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try updated.write(to: url, options: .atomic)
    }
}
