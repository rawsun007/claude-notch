import Foundation

/// Whether a built-in MCP server's tool call counts as dangerous, so it gets
/// the same red card and Touch ID gate as `rm -rf`.
///
/// `built_in` (Claude Code 2.1.337) marks the servers Claude Desktop ships
/// itself, and some of those run commands or change files. The tool name
/// alone (`mcp__desktop__run_command`) does not say that, so the card looked
/// like any other MCP call.
///
/// Only tools whose name says they run something or destroy something are
/// held. A danger flag overrides the user's own Always-allow rules (see
/// `enqueuePermission`), so flagging every click and keystroke of computer
/// use would turn a task of fifty clicks into fifty held cards that no rule
/// can quiet. Those keep the BUILT-IN MCP badge instead. Any word of the name
/// counts, not just the first, so `list_and_delete` is still held.
/// Servers that are not built in are untouched: this is no judgement on MCP.
enum McpBuiltInDanger {
    /// Words in a tool name that mean it runs code or destroys data.
    nonisolated static let actingWords: Set<String> = [
        "run", "exec", "execute", "shell", "bash", "zsh", "terminal", "command",
        "cmd", "eval", "script", "spawn", "process", "kill", "terminate",
        "delete", "remove", "rm", "erase", "wipe", "destroy", "trash",
        "write", "overwrite", "install", "uninstall", "sudo",
    ]

    /// The tool's own name, without `mcp__<server>__`.
    nonisolated static func baseName(_ toolName: String) -> String {
        toolName.components(separatedBy: "__").last ?? toolName
    }

    /// The words of a snake_case, kebab-case or camelCase name, lowercased.
    nonisolated static func words(_ name: String) -> [String] {
        var out: [String] = []
        var word = ""
        func flush() { if !word.isEmpty { out.append(word.lowercased()); word = "" } }
        var previousWasUpper = false
        for ch in name {
            if ch == "_" || ch == "-" || ch == " " || ch == "." {
                flush()
                previousWasUpper = false
                continue
            }
            // A capital after a lowercase letter starts a word (runCommand);
            // a run of capitals (runSQL) stays one word.
            if ch.isUppercase && !previousWasUpper { flush() }
            word.append(ch)
            previousWasUpper = ch.isUppercase
        }
        flush()
        return out
    }

    /// The danger reason to add to the card, or nil when there is none.
    nonisolated static func reason(server: McpServerInfo?, toolName: String) -> String? {
        guard server?.builtIn == true else { return nil }
        guard words(baseName(toolName)).contains(where: actingWords.contains) else { return nil }
        return L("A built-in MCP server can run commands or change files on this computer",
                 comment: "Danger reason on a card for a built-in MCP server tool that runs commands or deletes or writes files")
    }
}
