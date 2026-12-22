"""Small file helpers shared by every module that writes to disk."""

from __future__ import annotations

import os
import time

REPLACE_TRIES = 6
REPLACE_PAUSE = 0.1   # 6 tries over about half a second


def replace(src: str, dst: str, tries: int = REPLACE_TRIES, pause: float = REPLACE_PAUSE) -> None:
    """os.replace, retried briefly on PermissionError.

    On Windows a rename onto a file fails while another process holds it
    open without FILE_SHARE_DELETE: antivirus scanning settings.json for a
    moment, or a sync client. That clears in milliseconds, so try a few
    times before giving up. On Linux and macOS the first try succeeds.
    """
    for attempt in range(tries):
        try:
            os.replace(src, dst)
            return
        except PermissionError:
            if attempt == tries - 1:
                raise
            time.sleep(pause)


def write_private(path: str, text: str) -> None:
    """Replace a file in one step, readable by its owner only from the moment
    it exists: settings.json can carry API keys in its `env`."""
    tmp = path + ".claudenotch.tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
    replace(tmp, path)
