import Foundation

/// Which MCP server a tool call belongs to, from the `mcp_server` object that
/// PreToolUse and PermissionRequest hooks carry (Claude Code 2.1.274+).
///
/// `built_in` (2.1.337) is set by Claude Desktop on its own servers, some of
/// which run commands or control the computer. That is worth saying on the
/// card: the tool name alone (`mcp__computer__click`) does not tell you it
/// can act on your whole machine.
///
/// Everything here is untrusted input from a hook payload, so it is capped
/// and read defensively. Trust decisions follow Claude Code's own advice and
/// use `source`, never the name or the `mcp__<server>__` prefix.
struct McpServerInfo: Equatable {
    let name: String
    /// Where the definition came from: `plugin`, `sdk`, `user`, `project`...
    /// Unknown values are kept as they are.
    let source: String
    let builtIn: Bool

    nonisolated static let maxLength = 64

    nonisolated static func parse(_ payload: [String: Any]) -> McpServerInfo? {
        guard let obj = payload["mcp_server"] as? [String: Any],
              let rawName = obj["name"] as? String else { return nil }
        let name = clean(rawName)
        guard !name.isEmpty else { return nil }
        return McpServerInfo(name: name,
                             source: clean((obj["source"] as? String) ?? ""),
                             builtIn: (obj["built_in"] as? Bool) == true)
    }

    nonisolated private static func clean(_ s: String) -> String {
        String(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
            .map(Character.init).prefix(maxLength))
            .trimmingCharacters(in: .whitespaces)
    }
}
