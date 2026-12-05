#!/usr/bin/env python3
"""Seed shared MCP connections while preserving Codex's machine-local settings."""
import json
import os
import re
import sys
import tomllib
from pathlib import Path

sys.stdin.reconfigure(encoding="utf-8")
sys.stdout.reconfigure(encoding="utf-8", newline="\n")
raw = sys.stdin.read()
current = tomllib.loads(raw)
servers = current.get("mcp_servers", {})
repo = Path.home() / "projects/ai-brain"
direct_args = [(repo / "node_modules/tsx/dist/cli.mjs").as_posix(), (repo / "mcp/src/index.ts").as_posix()]
# The launcher is a POSIX shell script; Windows keeps starting node directly.
launcher = (Path.home() / ".local/bin/open-brain-mcp").as_posix() if os.name == "posix" else None


def toml_string(value):
    # JSON string syntax is valid TOML; keep non-ASCII characters readable.
    return json.dumps(value, ensure_ascii=False)


def use_launcher(text):
    """Point an entry that starts node directly at the launcher.

    Such an entry carries a node path the Codex app could resolve when it was
    written, often a versioned one that the next Node upgrade removes.
    """
    table = re.search(r"(?ms)^\[mcp_servers\.open-brain\]\n(.*?)(?=^\[|\Z)", text)
    if not table:
        return text
    # Callables, because a home path may hold characters a replacement template would interpret.
    body = re.sub(r"(?m)^command[ \t]*=.*$", lambda _: "command = " + toml_string(launcher), table.group(1), count=1)
    body = re.sub(r"(?ms)^args[ \t]*=[ \t]*\[.*?\][ \t]*$", lambda _: "args = []", body, count=1)
    rewritten = text[:table.start(1)] + body + text[table.end(1):]
    try:
        entry = tomllib.loads(rewritten)["mcp_servers"]["open-brain"]
    except (tomllib.TOMLDecodeError, KeyError):
        return text
    # An entry laid out in a way these line edits do not cover stays as it was.
    return rewritten if entry.get("command") == launcher and entry.get("args") == [] else text


blocks = []
entry = servers.get("open-brain")
if entry is None:
    command = toml_string(launcher) if launcher else '"node"'
    blocks.append(
        '[mcp_servers.open-brain]\n'
        f'command = {command}\n'
        f'args = {json.dumps([] if launcher else direct_args, ensure_ascii=False)}\n'
        f'cwd = {toml_string(repo.as_posix())}\n'
        'startup_timeout_sec = 30\n'
        '[mcp_servers.open-brain.env]\n'
        'OPEN_BRAIN_CLIENT = "codex"\n'
    )
elif launcher and Path(str(entry.get("command", ""))).name == "node" and entry.get("args") == direct_args:
    raw = use_launcher(raw)
if "exa" not in servers:
    blocks.append('[mcp_servers.exa]\nurl = "https://mcp.exa.ai/mcp"\n')
if blocks:
    raw = raw.rstrip() + "\n\n" + "\n".join(blocks)
tomllib.loads(raw)
sys.stdout.write(raw)
