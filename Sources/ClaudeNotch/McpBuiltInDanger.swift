import Foundation

/// Whether a built-in MCP server's tool call counts as dangerous, so it gets
/// the same red card and Touch ID gate as `rm -rf`.
///
/// `built_in` (Claude Code 2.1.337) marks the servers Claude Desktop ships
/// itself, and some of those run commands or drive the whole computer: a
/// click, a keystroke, a shell. The tool name alone (`mcp__computer__click`)
/// does not say that, so the card used to look like any other MCP call.
///
/// Reading is not acting, so tools that only look (list, get, screenshot...)
/// stay ordinary. Everything else on a built-in server is treated as acting,
/// because a name we do not recognise is safer held than waved through.
/// Servers that are not built in are untouched: this is no judgement on MCP.
enum McpBuiltInDanger {
    /// First word of a tool name that means it only reads.
    nonisolated static let readOnlyVerbs: Set<String> = [
        "get", "list", "read", "search", "find", "query", "view", "describe",
        "show", "status", "screenshot", "snapshot", "fetch", "check", "count",
        "info", "look", "observe", "wait", "inspect",
    ]

    /// The tool's own name, without `mcp__<server>__`.
    nonisolated static func baseName(_ toolName: String) -> String {
        toolName.components(separatedBy: "__").last ?? toolName
    }

    /// First word of a snake_case, kebab-case or camelCase name, lowercased.
    nonisolated static func firstWord(_ name: String) -> String {
        var word = ""
        for ch in name {
            if ch == "_" || ch == "-" || ch == " " { if !word.isEmpty { break } else { continue } }
            if ch.isUppercase && !word.isEmpty { break }
            word.append(ch)
        }
        return word.lowercased()
    }

    /// The danger reason to add to the card, or nil when there is none.
    nonisolated static func reason(server: McpServerInfo?, toolName: String) -> String? {
        guard server?.builtIn == true else { return nil }
        guard !readOnlyVerbs.contains(firstWord(baseName(toolName))) else { return nil }
        return L("A built-in MCP server can act on your whole computer", comment: "Danger reason on a card for a tool that acts on the computer through a built-in MCP server")
    }
}
