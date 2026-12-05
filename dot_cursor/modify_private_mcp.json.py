#!/usr/bin/env python3
"""Start Cursor's Open Brain server through the shared launcher, keeping everything else as it is.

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
launcher = {"command": os.path.expanduser("~/.local/bin/open-brain-mcp"), "args": []}
old_default = {
    "command": "npx",
    "args": ["tsx", os.path.normpath(os.path.expanduser("~/projects/ai-brain/mcp/src/index.ts"))],
}
entry = servers.get("open-brain")
if entry is None:
    servers["open-brain"] = launcher
elif {key: entry.get(key) for key in old_default} == old_default:
    # Only the entry this setup used to write is moved; anything else is the user's own.
    entry.update(launcher)
else:
    sys.stdout.write(raw)
    sys.exit(0)
# Cursor rewrites this file itself; keep its indentation and final newline so
# an apply changes the launcher lines and nothing else.
indented = re.search(r"^( +)\S", raw, re.M)
out = json.dumps(current, indent=len(indented.group(1)) if indented else 2, ensure_ascii=False)
sys.stdout.write(out + ("\n" if raw.endswith("\n") or not raw else ""))
