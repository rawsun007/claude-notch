"""disableAllHooks: the Claude Code setting that silences every hook, ours
included, so no card can appear. From 2.1.353 the value in user settings wins
over a project's settings.json. The Mac twin is HooksSwitch.swift.
"""
from __future__ import annotations

import json
import os
from typing import Callable

KEY = "disableAllHooks"
USER, ORGANIZATION = "user", "organization"


def _load(path: str):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def managed_path() -> str:
    if os.name == "nt":
        return os.path.join(os.environ.get("ProgramFiles") or r"C:\Program Files", "ClaudeCode", "managed-settings.json")
    return "/etc/claude-code/managed-settings.json"


def source(user: dict | None, managed: dict | None) -> str | None:
    """Whose settings turned the hooks off, or None. The organization first:
    with both on, removing the user's own changes nothing."""
    if (managed or {}).get(KEY) is True:
        return ORGANIZATION
    return USER if (user or {}).get(KEY) is True else None


def current(settings_path: str, managed: str | None = None) -> str | None:
    return source(_load(settings_path), _load(managed or managed_path()))


def turn_on(settings_path: str) -> None:
    """Remove the switch from the user's settings.json, every other key kept.
    A file that does not parse is left alone."""
    from . import fsutil
    if not os.path.exists(settings_path):
        return
    data = _load(settings_path)
    if data is None:
        raise ValueError(f"{settings_path} is not valid JSON, so ClaudeNotch left it alone.")
    if data.pop(KEY, None) is None:
        return
    fsutil.write_private(settings_path, json.dumps(data, indent=2) + "\n")


def install_and_turn_on(install: Callable[[], str]) -> str:
    """What the Install or Reinstall button runs."""
    path = install()
    turn_on(path)
    return path


def note(src: str | None) -> str:
    """What Settings adds after "Installed", empty when hooks run."""
    if src == ORGANIZATION:
        return " but switched off by your organization (disableAllHooks), so no cards can appear."
    if src == USER:
        return " but switched off (disableAllHooks), so no cards can appear. Reinstall hooks to turn them back on."
    return ""


def warning(src: str | None, command: str) -> str | None:
    """The line `--status` prints, or None when hooks are allowed to run."""
    if src == ORGANIZATION:
        return ("your organization has switched hooks off in Claude Code (disableAllHooks), "
                "so no cards can appear. Only an administrator can change that.")
    if src == USER:
        return ("hooks are switched off in your Claude Code settings (disableAllHooks), "
                f"so no cards can appear. Fix: {command} --enable-hooks")
    return None
