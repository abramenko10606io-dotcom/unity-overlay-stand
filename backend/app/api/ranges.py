"""HTTP Range parsing (single range only, as media players use it)."""
from __future__ import annotations

import re


class Unsatisfiable(ValueError):
    pass


def parse_range(header: str | None, total: int) -> tuple[int, int] | None:
    """Return inclusive (start, end), or None when the header must be ignored."""
    match = re.fullmatch(r"\s*bytes=(\d*)-(\d*)\s*", header or "")
    if not match or not (match[1] or match[2]):
        return None
    if not match[1]:  # suffix range: last N bytes
        length = int(match[2])
        if length == 0 or total == 0:
            raise Unsatisfiable()
        return max(0, total - length), total - 1
    start = int(match[1])
    end = min(int(match[2]), total - 1) if match[2] else total - 1
    if match[2] and int(match[2]) < start:
        return None
    if start >= total:
        raise Unsatisfiable()
    return start, end
