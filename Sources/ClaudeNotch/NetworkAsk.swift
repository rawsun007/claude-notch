import Foundation

/// Wording for "a sandboxed command wants to reach a new host".
///
/// Claude Code 2.1.339 asks about these instead of refusing when auto mode's
/// safety check cannot run. How that arrives on a hook is not documented, so
/// this reads what is likely and says nothing when it is not there: a card
/// titled "Run SandboxNetworkAccess" with no host on it is the thing to avoid,
/// and a guessed host would be worse than a blank one.
enum NetworkAsk {
    /// A tool name that is a network-access question rather than a tool.
    nonisolated static func isNetworkTool(_ tool: String) -> Bool {
        let t = tool.lowercased()
        return t.contains("network") && !t.hasPrefix("mcp__")
    }

    /// The host a payload names, if it names one. Hosts only: a value with a
    /// scheme or path is a URL and belongs to WebFetch's wording.
    nonisolated static func host(in input: [String: Any]) -> String? {
        for key in ["host", "hostname", "domain"] {
            guard let raw = input[key] as? String else { continue }
            let h = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !h.isEmpty, h.count <= 255, !h.contains("/"), !h.contains(" ") { return h }
        }
        return nil
    }
}
