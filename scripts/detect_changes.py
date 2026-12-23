#!/usr/bin/env python3
"""Report which CI job groups a change needs.

Rules, one per line, come from the ``RULES`` environment variable:

    name=REGEX     the group runs when any changed path matches
    name!=REGEX    the group runs when any changed path does not match

A pattern must match the whole path. ``BASE`` is the commit to compare with
HEAD. When it is empty or not in the clone, every group runs, so a failure to
work out the change never skips a check.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys


def parse_rules(text: str) -> list[tuple[str, bool, re.Pattern[str]]]:
    rules = []
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        match = re.fullmatch(r"([A-Za-z][A-Za-z0-9_-]*)(!?=)(.+)", line)
        if not match:
            raise ValueError(f"bad rule: {line!r} (expected name=REGEX or name!=REGEX)")
        name, operator, pattern = match.groups()
        rules.append((name, operator == "!=", re.compile(pattern)))
    if not rules:
        raise ValueError("no rules given")
    return rules


def changed_paths(base: str) -> list[str] | None:
    """Paths that differ between *base* and HEAD, or None if that is unknown."""
    if not base:
        return None
    known = subprocess.run(["git", "rev-parse", "--verify", "--quiet", f"{base}^{{commit}}"], capture_output=True)
    if known.returncode != 0:
        return None
    # --no-renames lists both sides of a move, so moving code into docs/ still counts.
    diff = subprocess.run(
        ["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"], check=True, capture_output=True
    )
    return [path for path in diff.stdout.decode("utf-8", "surrogateescape").split("\0") if path]


def decide(rules: list[tuple[str, bool, re.Pattern[str]]], paths: list[str] | None) -> dict[str, bool]:
    groups = {name: paths is None for name, _, _ in rules}
    for name, negated, pattern in rules:
        if any(bool(pattern.fullmatch(path)) != negated for path in paths or []):
            groups[name] = True
    return groups


def main() -> int:
    try:
        rules = parse_rules(os.environ.get("RULES", ""))
    except (ValueError, re.error) as error:
        print(f"::error::{error}", file=sys.stderr)
        return 1
    print("groups=" + json.dumps(decide(rules, changed_paths(os.environ.get("BASE", ""))), separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
