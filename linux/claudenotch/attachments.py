"""Images and documents sent with a prompt: ``attachments`` on the
UserPromptSubmit hook, from Claude Code 2.1.348. Only the counts are kept: an
entry can carry the path of a saved screenshot, which we have no use for. The
Mac twin is PromptAttachments.swift.
"""
from __future__ import annotations


def summary(payload: dict) -> str:
    """"2 images", "1 image, 1 document", or empty."""
    items = payload.get("attachments")
    kinds = [i.get("type") for i in items if isinstance(i, dict)] if isinstance(items, list) else []
    parts = []
    for kind in ("image", "document"):
        n = kinds.count(kind)
        if n:
            parts.append(f"{n} {kind}{'' if n == 1 else 's'}")
    return ", ".join(parts)
