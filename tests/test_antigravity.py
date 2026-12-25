"""Antigravity's `agy`: help on stderr, effort-suffixed model ids, and two separately limited quota pools."""
from datetime import datetime, timedelta, timezone
import importlib.util
import json
from pathlib import Path
import sys
import runpy
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "dot_local/lib"))
CLI = runpy.run_path(str(ROOT / "dot_local/bin/executable_agent-capacity"))
SPEC = importlib.util.spec_from_file_location("capacity_routing_agy", ROOT / "dot_local/lib/agent_capacity/routing.py")
assert SPEC and SPEC.loader
routing = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(routing)
NOW = datetime(2026, 12, 9, 22, 0, tzinfo=timezone.utc)

HELP = """Usage of agy:
  --effort                        Reasoning effort for the current CLI session (none|low|medium|high|xhigh|max)
  --model                         Model for the current CLI session

Available subcommands:
  acp             Start the Agent Client Protocol (ACP) stdio server
  models          List available models
  usage           Show account quota usage
"""
MODELS = """Fetching available models...
gemini-4-neon-high\tGemini 4 Neon (High)
gemini-4-neon-medium\tGemini 4 Neon (Medium)
gemini-4-neon-low\tGemini 4 Neon (Low)
gemini-4-carbon-medium\tGemini 4 Carbon (Medium)
gemini-4-hydrogen-high\tGemini 4 Hydrogen (High)
gemini-pro-orchestrator-neon\tOrchestrator (Neon)
gemini-pro-orchestrator\tOrchestrator (Carbon)
claude-opus-5-5-low\tClaude Opus 5.5 (Low)
claude-opus-5-5-medium\tClaude Opus 5.5 (Medium)
claude-sonnet-5-5-medium\tClaude Sonnet 5.5 (Medium)
"""


def usage(gemini=0.93, third_party=1.0, gemini_reset="2026-12-16T15:50:15Z", third_party_reset=None, status="SUCCESS"):
    def bucket(prefix, window, fraction, reset):
        row = {"id": prefix + "-" + ("weekly" if window == "weekly" else "5h"), "window": window,
               "remaining_fraction": fraction}
        if reset:
            row["reset_time"] = reset
        return row
    return json.dumps({"status": status, "response": "", "num_turns": 0, "command": {"name": "usage", "data": {"groups": [
        {"name": "Gemini Models", "buckets": [bucket("gemini", "weekly", gemini, gemini_reset),
                                              bucket("gemini", "5h", 0.98, "2026-12-10T03:30:26Z")]},
        {"name": "Claude and GPT models", "buckets": [bucket("3p", "weekly", third_party, third_party_reset),
                                                      bucket("3p", "5h", third_party, third_party_reset)]},
    ]}}})


class ProbeTest(unittest.TestCase):
    def probe(self, replies):
        calls = []

        def runner(argv, deadline, stderr_to_stdout=False):
            calls.append((tuple(argv[1:]), stderr_to_stdout))
            return replies[tuple(argv[1:])]

        return CLI["probe_antigravity"](5, binary="agy", runner=runner), calls

    def test_signed_in_cli_reports_models_and_both_pools_without_a_model_turn(self):
        result, calls = self.probe({("--help",): (0, HELP), ("models",): (0, MODELS), ("usage", "--json"): (0, usage())})
        self.assertEqual(result["errors"], [])
        self.assertEqual(result["status"], "ok")
        self.assertEqual(result["auth"]["status"], "authenticated")
        self.assertEqual(calls, [(("--help",), True), (("models",), False), (("usage", "--json"), False)])
        self.assertEqual([m["id"] for m in result["models"]["entries"]][:2], ["gemini-4-neon-high", "gemini-4-neon-medium"])
        scopes = [(w["scope"], w["name"], w["window_minutes"]) for w in result["quota"]["windows"]]
        self.assertEqual(scopes, [("antigravity_gemini", "gemini-weekly", 10080), ("antigravity_gemini", "gemini-5h", 300),
                                  ("antigravity_third_party", "3p-weekly", 10080), ("antigravity_third_party", "3p-5h", 300)])
        self.assertTrue(result["quota"]["usage_account_matches_cli"])

    def test_untouched_window_starts_a_full_window_from_now(self):
        result, _ = self.probe({("--help",): (0, HELP), ("models",): (0, MODELS), ("usage", "--json"): (0, usage())})
        gemini, _, weekly, _ = result["quota"]["windows"]
        self.assertFalse(gemini["reset_inferred"])
        self.assertEqual(gemini["resets_at"], "2026-12-16T15:50:15Z")
        self.assertTrue(weekly["reset_inferred"])
        self.assertEqual(weekly["remaining_percent"], 100)
        reset = datetime.fromisoformat(weekly["resets_at"].replace("Z", "+00:00"))
        self.assertAlmostEqual((reset - datetime.now(timezone.utc)).total_seconds(), 7 * 86400, delta=60)

    def test_a_used_window_without_a_reset_stays_unknown(self):
        raw = json.loads(usage(third_party=0.4))
        windows = CLI["parse_agy_usage"](raw)["windows"]
        self.assertIsNone(windows[2]["resets_at"])
        self.assertFalse(windows[2]["reset_inferred"])

    def test_an_empty_reset_reads_as_absent(self):
        raw = json.loads(usage())
        raw["command"]["data"]["groups"][1]["buckets"][0]["reset_time"] = ""
        self.assertTrue(CLI["parse_agy_usage"](raw)["windows"][2]["reset_inferred"])

    def test_malformed_groups_are_invalid_responses_not_crashes(self):
        for buckets in (None, [None], [{"id": "gemini-weekly", "window": ["weekly"], "remaining_fraction": 2}]):
            with self.subTest(buckets=buckets):
                raw = {"status": "SUCCESS", "command": {"data": {"groups": [{"name": "Gemini Models", "buckets": buckets}]}}}
                with self.assertRaises(CLI["ProbeError"]) as raised:
                    CLI["parse_agy_usage"](raw)
                self.assertEqual(raised.exception.code, "invalid_response")

    def test_bucket_ids_outrank_the_group_title(self):
        raw = json.loads(usage())
        raw["command"]["data"]["groups"][1]["name"] = "Gemini and partner models"
        self.assertEqual({w["scope"] for w in CLI["parse_agy_usage"](raw)["windows"][2:]}, {"antigravity_third_party"})

    def test_failed_usage_leaves_sign_in_and_quota_unknown(self):
        for reply in ((1, "Error: not signed in"), (0, usage(status="ERROR")), (0, "{}")):
            with self.subTest(reply=reply):
                result, _ = self.probe({("--help",): (0, HELP), ("models",): (0, MODELS), ("usage", "--json"): reply})
                self.assertEqual(result["status"], "partial")
                self.assertEqual(result["auth"]["status"], "unknown")
                self.assertEqual(result["quota"]["status"], "unknown")
                self.assertEqual(result["errors"][0]["operation"], "quota")

    def test_unadvertised_usage_is_never_run(self):
        result, calls = self.probe({("--help",): (0, HELP.replace("  usage ", "  other ")), ("models",): (0, MODELS)})
        self.assertNotIn((("usage", "--json"), False), calls)
        self.assertEqual(result["quota"]["reason"], "not_exposed_by_verified_cli_commands")

    def test_help_without_a_subcommand_list_stops_the_probe(self):
        result, calls = self.probe({("--help",): (0, "")})
        self.assertEqual(len(calls), 1)
        self.assertEqual(result["errors"], [{"operation": "help", "code": "command_failed"}])

    def test_missing_cli_is_unavailable(self):
        with patch("shutil.which", return_value=None):
            result = CLI["probe_antigravity"](5)
        self.assertEqual(result["status"], "unavailable")


def antigravity(gemini=93, third_party=100, gemini_reset=timedelta(days=6), fresh=True):
    def window(scope, name, remaining, reset, minutes):
        return {"scope": scope, "name": name, "status": "known", "used_percent": 100 - remaining,
                "remaining_percent": remaining, "resets_at": (NOW + reset).isoformat(), "window_minutes": minutes}
    observed = NOW if fresh else NOW - timedelta(hours=1)
    return {"provider": "antigravity", "status": "ok", "checked_at": NOW.isoformat(), "auth": {"status": "authenticated"},
            "models": {"status": "ok", "observed_at": NOW.isoformat(),
                       "entries": [{"id": line.split("\t")[0]} for line in MODELS.splitlines()[1:]]},
            "quota": {"status": "ok", "observed_at": observed.isoformat(), "usage_account_matches_cli": True,
                      "source": "fixture", "windows": [
                          window("antigravity_gemini", "gemini-weekly", gemini, gemini_reset, 10080),
                          window("antigravity_third_party", "3p-weekly", third_party, timedelta(days=7), 10080)]}}


def claude(remaining, left=timedelta(days=3)):
    return {"provider": "claude", "status": "ok", "checked_at": NOW.isoformat(), "auth": {"status": "authenticated"},
            "models": {"status": "unsupported", "entries": [], "observed_at": NOW.isoformat()},
            "quota": {"status": "ok", "observed_at": NOW.isoformat(), "usage_account_matches_cli": True,
                      "source": "fixture", "windows": [{"scope": "all_models", "name": "seven_day", "status": "known",
                                                        "used_percent": 100 - remaining, "remaining_percent": remaining,
                                                        "resets_at": (NOW + left).isoformat(), "window_minutes": 10080}]}}


class RoutingTest(unittest.TestCase):
    def route(self, task, rows):
        with patch.object(routing, "_now", return_value=NOW):
            return routing.recommendations({"providers": rows}, task)

    def test_effort_suffixes_are_stripped_without_eating_variant_names(self):
        for model_id, base in (("gemini-4-neon-none", "gemini-4-neon"), ("gemini-pro-orchestrator-medium", "gemini-pro-orchestrator"),
                               ("gemini-pro-orchestrator-argon", "gemini-pro-orchestrator-argon"),
                               ("gemini-pro-orchestrator-neon-high", "gemini-pro-orchestrator-neon"),
                               ("claude-opus-5-5-max", "claude-opus-5-5")):
            with self.subTest(model_id=model_id):
                self.assertEqual(routing.ANTIGRAVITY_MODEL.fullmatch(model_id).group(1), base)

    def test_each_model_is_one_candidate_named_by_its_base_id(self):
        ids = [c["model_id"] for c in self.route("writing", [antigravity()])["candidates"]]
        self.assertEqual(sorted(ids), sorted({"gemini-4-neon", "gemini-4-carbon", "gemini-4-hydrogen",
                                              "gemini-pro-orchestrator-neon", "gemini-pro-orchestrator",
                                              "claude-opus-5-5", "claude-sonnet-5-5"}))

    def test_neon_leads_writing_and_performance(self):
        for task in ("writing", "performance"):
            with self.subTest(task=task):
                chosen = self.route(task, [antigravity()])["recommended"]
                self.assertEqual((chosen["model_id"], chosen["reasoning_effort"]), ("gemini-4-neon", "medium"))

    def test_unrated_gemini_models_never_qualify(self):
        for task in routing.TASKS:
            for candidate in self.route(task, [antigravity()])["candidates"]:
                if candidate["family"] in ("carbon", "hydrogen", "orchestrator"):
                    with self.subTest(task=task, model=candidate["model_id"]):
                        self.assertIn("unsuitable_task_class", candidate["reasons"])

    def test_each_model_reads_only_its_own_pool(self):
        # A drained Gemini pool sends writing to Antigravity's Claude Opus, which draws on the other pool.
        result = self.route("writing", [antigravity(gemini=5)])
        self.assertEqual(result["recommended"]["model_id"], "claude-opus-5-5")
        self.assertEqual(result["recommended"]["scopes"], ["antigravity_third_party"])
        neon = next(c for c in result["candidates"] if c["family"] == "neon")
        self.assertIn("below_local_reserve", neon["reasons"])

    def test_neon_shares_the_top_tier_for_code_review_and_research(self):
        for task, peer in (("routine", ("claude", "opus")), ("substantial", ("claude", "fable")),
                           ("review", ("codex", "sol")), ("research", ("codex", "sol"))):
            with self.subTest(task=task):
                self.assertIn(("antigravity", "neon"), routing.TIERS[task][0])
                self.assertIn(peer, routing.TIERS[task][0])

    def test_antigravity_claude_ranks_wherever_native_claude_does(self):
        for task in routing.TASKS:
            for family in ("opus", "sonnet"):
                with self.subTest(task=task, family=family):
                    self.assertEqual(routing._tier(task, "antigravity", family), routing._tier(task, "claude", family))

    def test_native_claude_further_ahead_of_pace_is_surfaced_beside_a_same_tier_pick(self):
        # Native Claude never qualifies automatically; a measured same-tier route must not hide its spare allowance.
        result = self.route("routine", [antigravity(gemini=50, third_party=50), claude(remaining=90)])
        self.assertEqual(result["recommended"]["provider"], "antigravity")
        self.assertEqual(result["preferred_unverified"]["provider"], "claude")
        self.assertEqual(result["preferred_unverified"]["reasons"], ["model_availability_unverified"])

    def test_native_claude_behind_pace_is_not_surfaced(self):
        result = self.route("routine", [antigravity(), claude(remaining=20, left=timedelta(days=6))])
        self.assertEqual(result["recommended"]["provider"], "antigravity")
        self.assertIsNone(result["preferred_unverified"])


class BriefTest(unittest.TestCase):
    def test_a_lone_measured_pool_keeps_its_name(self):
        row = antigravity()
        del row["quota"]["windows"][1]["resets_at"]
        report: dict = {"providers": [row]}
        with patch.object(routing, "_now", return_value=NOW):
            report["routing_by_task"] = {task: routing.recommendations(report, task) for task in routing.TASKS}
        self.assertIn("antigravity Gemini weekly 93%", CLI["brief_summary"](report))

    def test_full_gemini_pool_does_not_hide_third_party_reserve(self):
        report: dict = {"providers": [antigravity(third_party=12)]}
        with patch.object(routing, "_now", return_value=NOW):
            report["routing_by_task"] = {task: routing.recommendations(report, task) for task in routing.TASKS}
        gemini, third_party = CLI["brief_summary"](report).split(". Suggested workers")[0].split("; ")
        self.assertNotIn("no automatic route", gemini)
        self.assertIn("no automatic route", third_party)

    def test_each_pool_is_shown_and_an_unstarted_window_has_no_reset_date(self):
        row = antigravity()
        row["quota"]["windows"][1]["reset_inferred"] = True
        report: dict = {"providers": [row]}
        with patch.object(routing, "_now", return_value=NOW):
            report["routing_by_task"] = {task: routing.recommendations(report, task) for task in routing.TASKS}
        brief = CLI["brief_summary"](report)
        self.assertIn("antigravity Gemini weekly 93% until 2026-12-15 22:00Z; antigravity Claude/GPT weekly 100% (unstarted).", brief)
        self.assertIn("writing antigravity/gemini-4-neon", brief)
        self.assertEqual(len(brief.splitlines()), 1)


if __name__ == "__main__":
    unittest.main()
