#!/usr/bin/env python3
"""Seed Grok Build's Claude compatibility choice while keeping everything the CLI writes itself."""
import re
import sys
import tomllib

sys.stdin.reconfigure(encoding="utf-8")
sys.stdout.reconfigure(encoding="utf-8", newline="\n")
raw = sys.stdin.read()
current = tomllib.loads(raw)

# Grok Build, which the Cursor CLI became, reads ~/.claude/CLAUDE.md on top of
# ~/.cursor/rules, and both carry the same guidelines. Only the CLAUDE.md scan is
# turned off: with Claude's MCP entries off as well, Open Brain is dropped rather
# than taken from the Cursor entry of the same name.
HEADER = re.compile(r"(?m)^[ \t]*\[[ \t]*compat[ \t]*\.[ \t]*claude[ \t]*\][ \t]*(?:#[^\n]*)?\n")

compat = current.get("compat", {})
claude = compat.get("claude", {}) if isinstance(compat, dict) else None
if isinstance(claude, dict) and "agents" not in claude:
    if HEADER.search(raw):
        seeded = HEADER.sub(lambda header: header.group() + "agents = false\n", raw, count=1)
    else:
        seeded = raw.rstrip() + ("\n\n" if raw.strip() else "") + "[compat.claude]\nagents = false\n"
    try:
        if tomllib.loads(seeded)["compat"]["claude"]["agents"] is False:
            raw = seeded
    except (tomllib.TOMLDecodeError, KeyError, TypeError):
        # The table is written in a layout neither edit fits, such as dotted keys or an inline table.
        # Left as it is: the cost is the guidelines loading twice, not a broken config.
        pass
sys.stdout.write(raw)
