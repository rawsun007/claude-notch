"""Built-in MCP tools that run commands or destroy data are dangerous cards.

Twin of the Mac's McpBuiltInDanger. ``mcp_server.built_in`` (Claude Code
2.1.337) marks the servers Claude Desktop ships itself; some of them run
commands or change files, which the tool name alone does not say. Only names
with a word that runs or destroys something are held: a danger flag outranks
Always-allow rules, so holding every click of computer use would leave no way
to quiet it. Servers that are not built in are untouched. Pure.
"""
from __future__ import annotations

import re

ACTING_WORDS = frozenset({
    "run", "exec", "execute", "shell", "bash", "zsh", "terminal", "command",
    "cmd", "eval", "script", "spawn", "process", "kill", "terminate",
    "delete", "remove", "rm", "erase", "wipe", "destroy", "trash",
    "write", "overwrite", "install", "uninstall", "sudo",
})

REASON = "A built-in MCP server can run commands or change files on this computer"


def is_builtin(payload) -> bool:
    """Whether the hook says this call's MCP server is a built-in one."""
    server = payload.get("mcp_server") if isinstance(payload, dict) else None
    return isinstance(server, dict) and server.get("built_in") is True


def base_name(tool: str) -> str:
    """The tool's own name, without ``mcp__<server>__``."""
    return tool.split("__")[-1]


def words(name: str) -> list[str]:
    """Words of a snake_case, kebab-case or camelCase name, lowercased. A run
    of capitals (runSQL) stays one word, as on the Mac."""
    out = []
    for part in re.split(r"[_\-. ]+", name):
        out += re.findall(r"[A-Z]+(?![a-z])|[A-Z]?[a-z0-9]+|[A-Z]+", part)
    return [w.lower() for w in out if w]


def reason(builtin: bool, tool: str) -> str | None:
    if not builtin:
        return None
    return REASON if any(w in ACTING_WORDS for w in words(base_name(tool))) else None
