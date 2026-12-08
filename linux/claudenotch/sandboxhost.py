"""Claude Code 2.1.339: with a proxy and the Bash sandbox both on, HTTP hooks
are sent through the sandbox's network rules, so the hook's own host must be
in ``sandbox.network.allowedDomains``. Ours is loopback; unlisted, every card
silently stops arriving. Pure rules plus a safe settings edit; the Mac twin is
SandboxReader.hookHostBlocked / SandboxHookFix.
"""
from __future__ import annotations

import json
import os

HOOK_HOST = "127.0.0.1"
_PROXY_KEYS = {"https_proxy", "http_proxy", "all_proxy"}


def _load(path: str):
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def _sets_proxy(mapping) -> bool:
    return isinstance(mapping, dict) and any(
        str(k).lower() in _PROXY_KEYS and str(v) != "" for k, v in mapping.items())


def blocked(files: list[dict], environ: dict | None = None) -> bool:
    """True when the sandbox is on, a proxy is set, and the hook host is not
    allowed. ``files`` are parsed settings objects, lowest precedence first."""
    env = os.environ if environ is None else environ
    enabled = False
    hosts: set[str] = set()
    proxy = _sets_proxy(env)
    for f in files:
        sb = f.get("sandbox")
        if isinstance(sb, dict):
            if isinstance(sb.get("enabled"), bool):
                enabled = sb["enabled"]
            net = sb.get("network")
            if isinstance(net, dict) and isinstance(net.get("allowedDomains"), list):
                hosts.update(d for d in net["allowedDomains"] if isinstance(d, str))
        if _sets_proxy(f.get("env")):
            proxy = True
    return enabled and proxy and not ({HOOK_HOST, "*"} & hosts)


def settings_files(claude_dir: str, managed: str | None = None) -> list[dict]:
    paths = [os.path.join(claude_dir, "settings.json")]
    paths.append(managed or "/etc/claude-code/managed-settings.json")
    return [d for d in (_load(p) for p in paths) if d is not None]


def allowing_hook(settings: dict | None) -> dict:
    """The settings with the hook host added, every other key untouched."""
    out = dict(settings or {})
    sb = dict(out.get("sandbox") or {})
    net = dict(sb.get("network") or {})
    domains = [d for d in (net.get("allowedDomains") or []) if isinstance(d, str)]
    if HOOK_HOST not in domains:
        domains.append(HOOK_HOST)
    net["allowedDomains"] = domains
    sb["network"] = net
    out["sandbox"] = sb
    return out


def apply(claude_dir: str) -> None:
    """Write the fix to the user's settings.json. A file that does not parse
    is left alone."""
    from . import fsutil
    path = os.path.join(claude_dir, "settings.json")
    current = None
    if os.path.exists(path):
        current = _load(path)
        if current is None:
            raise ValueError(f"{path} is not valid JSON, so ClaudeNotch left it alone.")
    os.makedirs(claude_dir, exist_ok=True)
    tmp = path + ".claudenotch.tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(allowing_hook(current), indent=2, sort_keys=True) + "\n")
    fsutil.replace(tmp, path)
