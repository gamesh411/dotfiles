"""Grok Build reports one subscription window and a wider catalog than the plan covers."""
from datetime import datetime, timedelta, timezone
import importlib.util
import json
from pathlib import Path
import os
import runpy
import subprocess
import sys
import tomllib
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "dot_local/lib"))
CLI = runpy.run_path(str(ROOT / "dot_local/bin/executable_agent-capacity"))
SPEC = importlib.util.spec_from_file_location("capacity_routing_grok", ROOT / "dot_local/lib/agent_capacity/routing.py")
assert SPEC and SPEC.loader
routing = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(routing)

HELP = """Grok Build TUI
Usage: grok [OPTIONS] [PROMPT]... [COMMAND]
Options:
  -m, --model <MODEL>
          Model ID to use
      --reasoning-effort <EFFORT>
          Reasoning effort for reasoning models [aliases: --effort]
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
  - gpt-6.3-astra
  - claude-opus-5-5
  - gemini-4-neon
"""
OLD_HELP = """Usage: cursor-agent [options] [command] [prompt...]
Commands:
  status         View authentication status
  models         List available models
"""


def usage(**changes):
    return json.dumps({"status": "ok", "plan": "Pro", "period": "monthly", "usedPercent": 38.5,
                       "resetsAt": "2026-12-13T11:05:32Z", "payAsYouGo": {"mode": "disabled"},
                       "partialFailure": None, **changes})


class GrokBuildProbeTest(unittest.TestCase):
    def setUp(self):
        self.enterContext(mock.patch.dict(os.environ, {key: "" for key in CLI["GROK_BUILD_OVERRIDES"]}))

    def probe(self, replies):
        calls = []

        def runner(argv, deadline):
            calls.append(argv[1:])
            return replies[tuple(argv[1:])]

        result = CLI["probe_cli"]("grok", 5, binary="grok", runner=runner)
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
                         ["grok-4.7", "grok-4.6"])
        self.assertEqual([m["id"] for m in result["models"]["entries"] if m["default"]], ["grok-4.7"])
        self.assertIs(result["models"]["reasoning_effort_flag"], True)
        quota = result["quota"]
        self.assertEqual((quota["status"], quota["source"], quota["usage_account_matches_cli"]),
                         ("ok", "grok usage --json", True))
        (window,) = quota["windows"]
        self.assertEqual((window["scope"], window["status"], window["resets_at"]),
                         ("grok_models", "known", "2026-12-13T11:05:32Z"))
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
        for reply, code in (((0, usage(partialFailure={"reason": "service"})), "usage_incomplete"),
                            ((0, usage(status="error")), "usage_incomplete"),
                            ((0, usage(usedPercent=None)), "invalid_response"),
                            ((0, usage(usedPercent=10 ** 309)), "invalid_response"),
                            ((0, usage(resetsAt="someone@example.test")), "invalid_response"),
                            ((0, usage(resetsAt="2026-12-13T11:05:32")), "invalid_response"),
                            ((0, "not json"), "invalid_response"), ((1, usage()), "command_failed")):
            with self.subTest(reply=reply[1][-60:], code=reply[0]):
                result, _ = self.probe({
                    ("--help",): (0, HELP),
                    ("about", "--json"): (0, json.dumps({"userEmail": "someone@example.test"})),
                    ("models",): (0, MODELS),
                    ("usage", "--json"): reply,
                })
                self.assertEqual(result["quota"]["status"], "unknown")
                self.assertEqual(result["quota"].get("windows", []), [])
                self.assertEqual((result["quota"]["source"], result["quota"]["reason"]),
                                 ("grok usage --json", code))
                self.assertNotIn("example.test", json.dumps(result))
                self.assertEqual(result["status"], "partial")

    def test_reset_time_is_reported_in_utc_whatever_offset_the_cli_used(self):
        parse = CLI["parse_cli_usage"]
        (window,) = parse(json.loads(usage(resetsAt="2026-12-13T16:05:32+05:00")))["windows"]
        self.assertEqual(window["resets_at"], "2026-12-13T11:05:32Z")
        # 31 March back to the last day February has.
        (window,) = parse(json.loads(usage(resetsAt="2028-03-31T00:00:00Z")))["windows"]
        self.assertEqual(window["window_minutes"], 31 * 24 * 60)
        (window,) = parse(json.loads(usage(resetsAt="0001-01-01T00:00:00Z")))["windows"]
        self.assertEqual((window["status"], window["window_minutes"]), ("known", None))

    def test_an_api_key_or_endpoint_override_keeps_plan_usage_from_guiding_the_route(self):
        for key in ("XAI_API_KEY", "GROK_CLI_CHAT_PROXY_BASE_URL"):
            with self.subTest(key=key), mock.patch.dict(os.environ, {key: "x"}):
                result, calls = self.probe({
                    ("--help",): (0, HELP),
                    ("about", "--json"): (0, json.dumps({"userEmail": "someone@example.test"})),
                    ("models",): (0, MODELS),
                })
                self.assertNotIn(["usage", "--json"], calls)
                self.assertEqual((result["quota"]["status"], result["quota"]["reason"]),
                                 ("unknown", "auth_or_endpoint_override"))
                result["checked_at"] = datetime.now(timezone.utc).isoformat()
                routed = routing.recommendations({"providers": [result]}, "tiny")
                self.assertIsNone(routed["recommended"])
                self.assertIsNone(routed["preferred_unverified"])
                grok = next(c for c in routed["candidates"] if c["model_id"] == "grok-4.7")
                self.assertIn("quota_source_override", grok["reasons"])

    def test_bullets_after_the_model_list_are_not_models(self):
        listed = CLI["parse_cli_models"](
            "Available models:\n\n  * grok-4.7 (default)\n  - grok-4.6\n\nNotes:\n  - grok-9.9 (retired)\n")
        self.assertEqual([row["id"] for row in listed], ["grok-4.7", "grok-4.6"])

    def test_cursor_status_alone_never_selects_a_legacy_quota_source(self):
        result, calls = self.probe({("--help",): (0, OLD_HELP), ("models",): (0, MODELS)})
        self.assertEqual(result["quota"]["status"], "unknown")
        self.assertNotIn(["status", "--format", "json"], calls)

    def test_weekly_plan_with_paid_overages_has_only_included_grok_capacity(self):
        result, _ = self.probe({
            ("--help",): (0, HELP + "  status  Legacy status\n"),
            ("about", "--json"): (0, json.dumps({"userEmail": "someone@example.test"})),
            ("models",): (0, MODELS),
            ("usage", "--json"): (0, usage(period="weekly", usedPercent=0.97, payAsYouGo={"mode": "unlimited"})),
        })
        window, = result["quota"]["windows"]
        self.assertAlmostEqual(window["remaining_percent"], 99.03)
        self.assertEqual(window["window_minutes"], 10080)
        self.assertEqual(result["provider"], "grok")
        self.assertEqual([m["id"] for m in result["models"]["entries"]], ["grok-4.7", "grok-4.6"])


class GrokBuildRoutingTest(unittest.TestCase):
    def recommend(self, catalog, task="tiny", effort_flag=True):
        now = datetime(2026, 12, 5, 12, tzinfo=timezone.utc)
        window = {"scope": "grok_models", "name": "plan", "status": "known", "used_percent": 38.5,
                  "remaining_percent": 61.5, "resets_at": (now + timedelta(days=8)).isoformat(),
                  "window_minutes": 30 * 24 * 60}
        grok = {"provider": "grok", "status": "ok", "checked_at": now.isoformat(),
                  "auth": {"status": "authenticated"},
                  "models": {"status": "ok", "reasoning_effort_flag": effort_flag,
                             "entries": [{"id": name, "model": name} for name in catalog]},
                  "quota": {"status": "ok", "observed_at": now.isoformat(), "usage_account_matches_cli": True,
                            "windows": [window]}}
        with mock.patch.object(routing, "_now", return_value=now):
            return routing.recommendations({"providers": [grok]}, task)

    def test_newest_bare_grok_model_is_the_grok_route_at_high_effort(self):
        result = self.recommend(["default", "grok-4.7", "grok-4.6", "grok-4.5", "composer-2.5", "gpt-6.2-sol"])
        chosen = result["recommended"]
        self.assertEqual((chosen["provider"], chosen["model_id"], chosen["reasoning_effort"]),
                         ("grok", "grok-4.7", "high"))
        older = {c["model_id"]: c["reasons"] for c in result["candidates"] if c["model_id"] in ("grok-4.6", "grok-4.5")}
        self.assertEqual(set(older), {"grok-4.6", "grok-4.5"})
        for reasons in older.values():
            self.assertIn("grok_model_not_latest", reasons)
        self.assertNotIn("gpt-6.2-sol", [c["model_id"] for c in result["candidates"]])

    def test_no_other_model_can_be_suggested_even_manually(self):
        for task in routing.TASKS:
            result = self.recommend(["default", "auto", "router", "claude-opus-5-5", "gpt-6.3-astra",
                                     "gemini-4-neon", "grok-4.7-high-fast", "grok-4.7-pro"], task)
            self.assertEqual(result["candidates"], [])
            self.assertIsNone(result["preferred_unverified"])

    def test_missing_effort_flag_blocks_routing(self):
        result = self.recommend(["grok-4.7"], effort_flag=False)
        self.assertIsNone(result["recommended"])
        self.assertIsNone(result["preferred_unverified"])

    def test_plan_wide_usage_counts_against_the_grok_route(self):
        chosen = self.recommend(["grok-4.7"])["recommended"]
        self.assertEqual([w["scope"] for w in chosen["windows"]], ["grok_models"])
        self.assertEqual(chosen["remaining_percent"], 61.5)



class GrokBuildConfigTest(unittest.TestCase):
    def seed(self, text):
        return subprocess.run([sys.executable, str(ROOT / "dot_grok/modify_private_config.toml.py")],
                              input=text, text=True, check=True, capture_output=True).stdout

    def test_claude_instructions_scan_is_turned_off_once_and_other_settings_survive(self):
        for existing in ("", '# mine\n[models]\ndefault = "grok-4.7"\n', "[compat.cursor]\nrules = true\n",
                         "[compat.claude]\nhooks = false\n",
                         "  [ compat . claude ]  # keep the hooks\nhooks = false\n\n[models]\ndefault = \"x\"\n"):
            with self.subTest(existing=existing):
                seeded = self.seed(existing)
                expected = tomllib.loads(existing)
                expected.setdefault("compat", {}).setdefault("claude", {})["agents"] = False
                self.assertEqual(tomllib.loads(seeded), expected)
                for line in existing.splitlines():
                    self.assertIn(line, seeded.splitlines())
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
