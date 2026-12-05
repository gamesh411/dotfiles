"""The Cursor CLI became Grok Build: no `status` command, bare model ids, and a first-party usage command."""
from datetime import datetime, timedelta, timezone
import importlib.util
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tomllib
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[1]
CLI = runpy.run_path(str(ROOT / "dot_local/bin/executable_agent-capacity"))
SPEC = importlib.util.spec_from_file_location("capacity_routing_grok", ROOT / "dot_local/lib/agent_capacity/routing.py")
assert SPEC and SPEC.loader
routing = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(routing)

HELP = """Grok Build TUI
Usage: grok [OPTIONS] [PROMPT]... [COMMAND]
Commands:
  about          Display version, system, and account information
  login          Sign in to Grok
  models         List available models and exit
  update         Check for updates or install a specific version
  usage          Print your plan's usage limit, or a session's persisted token and cost usage
"""
MODELS = """You are logged in with cursor.com.

Default model: grok-4.7

Available models:
  - default
  * grok-4.7 (default)
  - grok-4.6
  - composer-2.5
  - gpt-6.2-sol
"""
OLD_HELP = """Usage: cursor-agent [options] [command] [prompt...]
Commands:
  status         View authentication status
  models         List available models
"""
OLD_MODELS = "  grok-4.7-high-fast - Grok 4.7 High Fast (default)\n  grok-4.7-low-fast - Grok 4.7 Low Fast\n"


def usage(**changes):
    return json.dumps({"status": "ok", "plan": "Pro", "period": "monthly", "usedPercent": 38.5,
                       "resetsAt": "2026-12-13T11:05:32Z", "payAsYouGo": {"mode": "disabled"},
                       "partialFailure": None, **changes})


class GrokBuildProbeTest(unittest.TestCase):
    def probe(self, replies, quota_probe=None):
        calls = []

        def runner(argv, deadline):
            calls.append(argv[1:])
            return replies[tuple(argv[1:])]

        result = CLI["probe_cli"]("cursor", 5, binary="cursor-agent", runner=runner, quota_probe=quota_probe)
        return result, calls

    def test_signed_in_cli_reports_auth_models_and_plan_usage_without_the_hidden_status_command(self):
        result, calls = self.probe({
            ("--help",): (0, HELP),
            ("about", "--json"): (0, json.dumps({"cliVersion": "2.0.13", "userEmail": "someone@example.test"})),
            ("models",): (0, MODELS),
            ("usage", "--json"): (0, usage()),
        })
        self.assertEqual(result["errors"], [])
        self.assertEqual(result["status"], "ok")
        self.assertEqual(result["auth"]["status"], "authenticated")
        self.assertNotIn("someone@example.test", json.dumps(result))
        self.assertEqual([m["id"] for m in result["models"]["entries"]],
                         ["default", "grok-4.7", "grok-4.6", "composer-2.5", "gpt-6.2-sol"])
        self.assertEqual([m["id"] for m in result["models"]["entries"] if m["default"]], ["grok-4.7"])
        quota = result["quota"]
        self.assertEqual((quota["status"], quota["source"], quota["usage_account_matches_cli"]),
                         ("ok", "cursor-agent usage --json", True))
        (window,) = quota["windows"]
        self.assertEqual((window["scope"], window["status"], window["resets_at"]),
                         ("all_models", "known", "2026-12-13T11:05:32Z"))
        self.assertAlmostEqual(window["used_percent"] + window["remaining_percent"], 100)
        self.assertAlmostEqual(window["remaining_percent"], 61.5)
        # 13 November to 13 December.
        self.assertEqual(window["window_minutes"], 30 * 24 * 60)
        self.assertNotIn(["status", "--format", "json"], calls)

    def test_signed_out_cli_is_unauthenticated_and_its_usage_is_not_asked_for(self):
        for email in (None, "Not logged in"):
            with self.subTest(email=email):
                result, calls = self.probe({
                    ("--help",): (0, HELP),
                    ("about", "--json"): (0, json.dumps({"cliVersion": "2.0.13", "userEmail": email})),
                    ("models",): (0, "You are not authenticated.\n\nAvailable models:\n  * default (default)\n"),
                })
                self.assertEqual(result["auth"]["status"], "unauthenticated")
                self.assertNotIn(["usage", "--json"], calls)
                self.assertEqual(result["quota"]["status"], "unknown")

    def test_usage_the_cli_could_not_fully_read_is_not_a_known_quota(self):
        for reply in ((0, usage(partialFailure={"reason": "service"})), (0, usage(status="error")),
                      (0, usage(usedPercent=None)), (0, "not json"), (1, usage())):
            with self.subTest(reply=reply[1][:40], code=reply[0]):
                result, _ = self.probe({
                    ("--help",): (0, HELP),
                    ("about", "--json"): (0, json.dumps({"userEmail": "someone@example.test"})),
                    ("models",): (0, MODELS),
                    ("usage", "--json"): reply,
                })
                self.assertEqual(result["quota"]["status"], "unknown")
                self.assertEqual(result["quota"].get("windows", []), [])
                self.assertEqual(result["status"], "partial")

    def test_older_cli_keeps_its_status_command_and_the_endpoint_probe(self):
        asked = []

        def quota_probe(provider, timeout, auth_snapshot):
            asked.append(auth_snapshot)
            return {"status": "ok", "source": "endpoint", "windows": []}

        result, calls = self.probe({
            ("--help",): (0, OLD_HELP),
            ("status", "--format", "json"): (0, json.dumps({"isAuthenticated": True})),
            ("models",): (0, OLD_MODELS),
        }, quota_probe=quota_probe)
        self.assertEqual(result["auth"]["source"], "cursor-agent status --format json")
        self.assertEqual([m["id"] for m in result["models"]["entries"]], ["grok-4.7-high-fast", "grok-4.7-low-fast"])
        self.assertEqual(asked, [{"isAuthenticated": True}])
        self.assertEqual(result["quota"]["source"], "endpoint")
        self.assertNotIn(["usage", "--json"], calls)


class GrokBuildRoutingTest(unittest.TestCase):
    def recommend(self, catalog, task="tiny"):
        now = datetime(2026, 12, 5, 12, tzinfo=timezone.utc)
        window = {"scope": "all_models", "name": "plan", "status": "known", "used_percent": 38.5,
                  "remaining_percent": 61.5, "resets_at": (now + timedelta(days=8)).isoformat(),
                  "window_minutes": 30 * 24 * 60}
        cursor = {"provider": "cursor", "status": "ok", "checked_at": now.isoformat(),
                  "auth": {"status": "authenticated"},
                  "models": {"status": "ok", "entries": [{"id": name, "model": name} for name in catalog]},
                  "quota": {"status": "ok", "observed_at": now.isoformat(), "usage_account_matches_cli": True,
                            "windows": [window]}}
        with mock.patch.object(routing, "_now", return_value=now):
            return routing.recommendations({"providers": [cursor]}, task)

    def test_newest_bare_grok_model_is_the_cursor_route_at_high_effort(self):
        result = self.recommend(["default", "grok-4.7", "grok-4.6", "grok-4.5", "composer-2.5", "gpt-6.2-sol"])
        chosen = result["recommended"]
        self.assertEqual((chosen["provider"], chosen["model_id"], chosen["reasoning_effort"]),
                         ("cursor", "grok-4.7", "high"))
        older = {c["model_id"]: c["reasons"] for c in result["candidates"] if c["model_id"] in ("grok-4.6", "grok-4.5")}
        self.assertEqual(set(older), {"grok-4.6", "grok-4.5"})
        for reasons in older.values():
            self.assertIn("cursor_model_not_latest_high_fast", reasons)
        self.assertNotIn("gpt-6.2-sol", [c["model_id"] for c in result["candidates"]])

    def test_plan_wide_usage_counts_against_the_grok_route(self):
        chosen = self.recommend(["grok-4.7"])["recommended"]
        self.assertEqual([w["scope"] for w in chosen["windows"]], ["all_models"])
        self.assertEqual(chosen["remaining_percent"], 61.5)



class GrokBuildConfigTest(unittest.TestCase):
    def seed(self, text):
        return subprocess.run([sys.executable, str(ROOT / "dot_grok/modify_private_config.toml.py")],
                              input=text, text=True, check=True, capture_output=True).stdout

    def test_claude_instructions_scan_is_turned_off_once_and_other_settings_survive(self):
        for existing in ("", '[models]\ndefault = "grok-4.7"\n', "[compat.cursor]\nrules = true\n",
                         "[compat.claude]\nhooks = false\n"):
            with self.subTest(existing=existing):
                seeded = self.seed(existing)
                parsed = tomllib.loads(seeded)
                self.assertIs(parsed["compat"]["claude"]["agents"], False)
                self.assertEqual({**tomllib.loads(existing), "compat": parsed["compat"]}, parsed)
                self.assertNotIn("mcps", parsed["compat"]["claude"])
                self.assertEqual(self.seed(seeded), seeded)

    def test_a_choice_the_user_already_made_is_kept(self):
        for existing in ("[compat.claude]\nagents = true\n", "compat.claude.agents = true\n",
                         "[compat]\nclaude = { agents = true }\n"):
            with self.subTest(existing=existing):
                self.assertEqual(self.seed(existing), existing)

    def test_a_layout_the_seed_cannot_extend_is_left_alone(self):
        existing = "[compat]\nclaude = { hooks = false }\n"
        self.assertEqual(self.seed(existing), existing)

if __name__ == "__main__":
    unittest.main()
