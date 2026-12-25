"""Remember routes that just refused real work, so the next best one is used.

A quota probe cannot see every dead route: a suspended subscription may still
report allowance. Callers record the failure they hit, routing skips that route
until the entry expires, and the next attempt after that finds out whether it
works again. Nothing has to be removed when a subscription lapses or re-added
when it returns. Error text is only classified, never stored.
"""
import json
import math
import os
from pathlib import Path
import re
import time

# Access problems need the user, and no probe shows when they are solved. A spent limit is different: the free
# quota probe already excludes an empty pool and sees its reset, so the record only covers a probe that disagrees.
COOLDOWN_SECONDS = {"access": 12 * 3600, "limit": 600, "error": 600}
LIMIT = re.compile(r"\b429\b|rate.?limit|usage.?limit|limit (?:reached|exceeded)|too many requests"
                   r"|quota|exhausted|out of credits|insufficient credits", re.I)
ACCESS = re.compile(r"\b40[123]\b|unauthori[sz]ed|unauthenticated|forbidden|access denied|permission denied"
                    r"|(?:not|please) (?:logged|signed|log|sign) ?in|\blog ?in\b|authenticat|credentials"
                    r"|api.?key|subscri|billing|payment|entitle", re.I)
ANTIGRAVITY_CLAUDE = re.compile(r"claude-")


def failures_path():
    return Path.home() / ".cache" / "agent-capacity" / "route-failures.json"


def classify(text):
    # A spent limit often advises upgrading the subscription, so limits are checked first.
    return "limit" if LIMIT.search(text) else "access" if ACCESS.search(text) else "error"


def _valid(row):
    return (isinstance(row, dict) and isinstance(row.get("provider"), str)
            and (row.get("model") is None or isinstance(row["model"], str))
            and row.get("reason") in COOLDOWN_SECONDS
            and all(type(row.get(key)) in (int, float) and math.isfinite(row[key]) for key in ("at", "until")))


def active(now=None):
    now = time.time() if now is None else now
    try:
        rows = json.loads(failures_path().read_text()).get("failures")
    except (OSError, ValueError, AttributeError):
        return []
    # A clock set back must not keep a route out for longer than its cooldown.
    return [row for row in rows if _valid(row) and row["at"] <= now < row["until"]] if isinstance(rows, list) else []


def _write(rows):
    path = failures_path()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    # Editors and agents record concurrently; a rename keeps every reader on a whole file.
    temporary = path.with_name(path.name + "." + str(os.getpid()) + ".tmp")
    with os.fdopen(os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as stream:
        json.dump({"schema": 1, "failures": rows}, stream)
    os.replace(temporary, path)


def record(provider, model, reason, now=None):
    now = time.time() if now is None else now
    row = {"provider": provider, "model": model, "reason": reason, "at": now, "until": now + COOLDOWN_SECONDS[reason]}
    _write([r for r in active(now) if (r["provider"], r["model"]) != (provider, model)] + [row])
    return row


def clear(provider, now=None):
    _write([r for r in active(now) if r["provider"] != provider])


def blocks(row, provider, model):
    """Lost access takes out the provider, a limit its quota pool, and any other fault the one model."""
    if row["provider"] != provider:
        return False
    if row["reason"] == "access" or row["model"] is None:
        return True
    if row["reason"] == "limit":
        return provider != "antigravity" or bool(ANTIGRAVITY_CLAUDE.match(row["model"])) == bool(ANTIGRAVITY_CLAUDE.match(model))
    return row["model"] == model
