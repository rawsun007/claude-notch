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
