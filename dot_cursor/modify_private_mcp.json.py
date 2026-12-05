#!/usr/bin/env python3
"""Start Cursor's Open Brain server through the shared launcher, keeping its other servers.

The .py extension is what picks the interpreter on Windows, which has no shebang
support; chezmoi strips it from the target name on every platform.
"""
import io
import json
import os
import re
import sys
import typing

typing.cast(io.TextIOWrapper, sys.stdin).reconfigure(encoding="utf-8")
typing.cast(io.TextIOWrapper, sys.stdout).reconfigure(encoding="utf-8", newline="\n")

raw = sys.stdin.read()
# The launcher is a POSIX shell script, so Windows keeps whatever it has.
if sys.platform == "win32":
    sys.stdout.write(raw)
    sys.exit(0)

current = json.loads(raw) if raw.strip() else {}
servers = current.setdefault("mcpServers", {})
servers["open-brain"] = {
    **servers.get("open-brain", {}),
    "command": os.path.expanduser("~/.local/bin/open-brain-mcp"),
    "args": [],
}
# Cursor rewrites this file itself; keep its indentation and final newline so
# an apply changes the launcher lines and nothing else.
indented = re.search(r"^( +)\S", raw, re.M)
out = json.dumps(current, indent=len(indented.group(1)) if indented else 2, ensure_ascii=False)
sys.stdout.write(out + ("\n" if raw.endswith("\n") or not raw else ""))
