"""What a recursive ``rm`` would really delete, as full paths.

``rm -rf build`` says nothing about WHICH build: that depends on the session's
folder and on any ``cd`` earlier in the same line. This works the paths out the
way the shell would, and where it cannot (a variable, a folder the command
picks as it runs) it gives the text as written rather than a path that may be
wrong. Display only: danger.py decides what is dangerous. The Mac twin is
DeleteTargets.swift; keep them in step.
"""
from __future__ import annotations

import os
import re
from dataclasses import dataclass

MAX_LINES = 3
END, OPEN, CLOSE = "end", "open", "close"
_SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "fish"}
_PREFIXES = {"sudo", "env", "command", "exec", "nohup", "time", "then", "do", "else", "{", "!"}
_OPTIONS_WITH_VALUE = {"-u", "-g", "-p", "-h"}
_HEREDOC = re.compile(r"""<<-?\s*['"]?(\w+)['"]?[^\n]*\n[\s\S]*?\n\s*\1\b""")
_DRIVE = re.compile(r"^[A-Za-z]:(/|$)")


@dataclass
class Word:
    text: str = ""
    dynamic: bool = False   # holds a $ or a backtick the shell would expand
    tilde: bool = False     # starts with a ~ the shell would expand


def tokens(command: str) -> list:
    """Words and the points where commands end. Quotes and escapes are
    resolved, redirections, comments and heredoc bodies dropped."""
    src = _HEREDOC.sub("", command)
    n = len(src)
    out: list = []
    word: Word | None = None
    skip_next = False   # the word after a redirection is a file
    i = 0

    def flush():
        nonlocal word, skip_next
        if word is None:
            return
        if skip_next:
            skip_next = False
        else:
            out.append(word)
        word = None

    while i < n:
        c = src[i]
        if c == "'":
            word = word or Word()
            i += 1
            while i < n and src[i] != "'":
                word.text += src[i]
                i += 1
        elif c == '"':
            word = word or Word()
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\" and i + 1 < n and src[i + 1] in '"\\$`':
                    i += 1
                elif src[i] in "$`":
                    word.dynamic = True
                word.text += src[i]
                i += 1
        elif c == "\\":
            if i + 1 < n:
                i += 1
                if src[i] != "\n":
                    word = word or Word()
                    word.text += src[i]
        elif c in " \t":
            flush()
        elif c in "\n;|&":
            flush()
            skip_next = False
            out.append(END)
        elif c in "()":
            flush()
            out.append(OPEN if c == "(" else CLOSE)
        elif c in "<>":
            if word is not None and word.text.isdigit():
                word = None     # `2>file`: the digits belong to the redirection
            flush()
            while i + 1 < n and src[i + 1] in ">&|<":
                i += 1
            skip_next = True
        elif c == "`" or (c == "$" and i + 1 < n and src[i + 1] == "("):
            # `$(...)` or backticks: one word, whatever is inside.
            word = word or Word()
            word.dynamic = True
            word.text += c
            depth = 0
            while i + 1 < n:
                i += 1
                word.text += src[i]
                if c == "`":
                    if src[i] == "`":
                        break
                    continue
                depth += {"(": 1, ")": -1}.get(src[i], 0)
                if src[i] == ")" and depth == 0:
                    break
        elif c == "#" and word is None:
            while i + 1 < n and src[i + 1] != "\n":
                i += 1
        else:
            if word is None:
                word = Word(tilde=c == "~")
            if c == "$":
                word.dynamic = True
            word.text += c
        i += 1
    flush()
    return out


def paths(command: str, cwd: str, home: str | None = None) -> list[str]:
    """The targets of every recursive rm, in order, without repeats. ``~`` is
    the home folder; a relative path in an unknown folder is ``…/name``."""
    home = (home if home is not None else os.path.expanduser("~")).replace("\\", "/")
    found: list[str] = []
    _scan(command, cwd.replace("\\", "/") or None, home, 0, found)
    return found


def _scan(command: str, base: str | None, home: str, depth: int, found: list[str]) -> None:
    outer: list[str | None] = []
    words: list[Word] = []

    def run(base):
        at = _command_index(words)
        if at is None:
            return base
        name = words[at].text.rsplit("/", 1)[-1]
        args = words[at + 1:]
        if name in ("cd", "pushd"):
            to = next((a for a in args if not a.text.startswith("-") or a.text == "-"), None)
            if to is None:
                return home
            return None if to.text == "-" else _absolute(to, base, home)
        if name == "rm":
            for p in _targets(args, base, home):
                if p not in found:
                    found.append(p)
        elif name in _SHELLS and depth < 2:
            for k, a in enumerate(args[:-1]):
                if a.text.startswith("-") and not a.text.startswith("--") and a.text.endswith("c"):
                    _scan(args[k + 1].text, base, home, depth + 1, found)
                    break
        return base

    for tok in tokens(command) + [END]:
        if isinstance(tok, Word):
            words.append(tok)
            continue
        base = run(base)
        words.clear()
        if tok == OPEN:
            outer.append(base)
        elif tok == CLOSE and outer:
            base = outer.pop()


def _command_index(words: list[Word]) -> int | None:
    """Where the real command starts, past `sudo -u me`, `FOO=1` and the like."""
    i, after_prefix = 0, False
    while i < len(words):
        t = words[i].text
        if t in _PREFIXES:
            after_prefix = True
            i += 1
        elif after_prefix and t.startswith("-"):
            i += 2 if t in _OPTIONS_WITH_VALUE else 1
        elif re.match(r"[A-Za-z_]\w*=", t):
            i += 1
        else:
            return i
    return None


def _targets(args: list[Word], base: str | None, home: str) -> list[str]:
    recursive = options_ended = False
    operands = []
    for a in args:
        if not options_ended and a.text == "--":
            options_ended = True
        elif not options_ended and a.text.startswith("-") and len(a.text) > 1:
            if a.text == "--recursive" or (not a.text.startswith("--") and re.search("[rR]", a.text)):
                recursive = True
        elif a.text:
            operands.append(a)
    if not recursive:
        return []
    out = []
    for w in operands:
        full = _absolute(w, base, home)
        out.append(_short(full, home) if full is not None else w.text if w.dynamic else "…/" + w.text)
    return out


def _absolute(w: Word, base: str | None, home: str) -> str | None:
    """The word as an absolute path, or None when only the shell could say."""
    t, dynamic = w.text, w.dynamic
    for v in ("${HOME}", "$HOME"):
        if dynamic and (t == v or t.startswith(v + "/")):
            t = home + t[len(v):]
            dynamic = "$" in t or "`" in t
    if dynamic:
        return None
    if w.tilde:
        if t != "~" and not t.startswith("~/"):
            return None     # ~someone
        t = home + t[1:]
    if t.startswith("/") or _DRIVE.match(t):
        return _normalized(t)
    return None if base is None else _normalized(base + "/" + t)


def _normalized(path: str) -> str:
    """``.`` and ``..`` resolved by name alone, no disk access."""
    drive, rest = (path[:2], path[2:]) if _DRIVE.match(path) else ("", path)
    parts: list[str] = []
    for p in rest.split("/"):
        if p == "..":
            del parts[-1:]
        elif p not in ("", "."):
            parts.append(p)
    return drive + "/" + "/".join(parts)


def _short(path: str, home: str) -> str:
    if path == home:
        return "~"
    return "~" + path[len(home):] if path.startswith(home + "/") else path


def lines(tool: str, tool_input: dict, cwd: str, home: str | None = None) -> list[str]:
    """What a card shows: "Deletes ~/app/build", at most three, then how many
    were left out. The caller redacts."""
    if tool != "Bash":
        return []
    found = paths(str(tool_input.get("command") or ""), cwd, home)
    named = {"/": "/ (the whole disk)", "~": "~ (your whole home folder)"}
    out = [f"Deletes {named.get(p, p)}" for p in found[:MAX_LINES]]
    if len(found) > MAX_LINES:
        out.append(f"and {len(found) - MAX_LINES} more")
    return out
