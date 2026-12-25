"""The hook's emitted context and worker silence are public output contracts."""
import os
from pathlib import Path
import runpy
import subprocess
import sys
import unittest


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "dot_local/lib"))
CLI = ROOT / "dot_local/bin/executable_agent-capacity"


def by_task(candidates, recommended=None, unverified=None):
    tasks = runpy.run_path(str(ROOT / "dot_local/lib/agent_capacity/routing.py"))["TASKS"]
    return {task: {"candidates": candidates, "recommended": (recommended or {}).get(task),
                   "preferred_unverified": (unverified or {}).get(task)} for task in tasks}


class CapacityBriefTest(unittest.TestCase):
    def test_unknown_quota_keeps_manual_delegation_available(self):
        brief = runpy.run_path(str(CLI))["brief_summary"]({
            "providers": [{"provider": name} for name in ("codex", "claude", "grok")],
            "routing_by_task": by_task([]),
        })
        for name in ("codex", "claude", "grok"):
            self.assertIn(name + " unknown", brief)
        self.assertIn("routine none automatic", brief)
        self.assertEqual(len(brief.splitlines()), 1)

    def test_all_subscription_windows_survive_even_without_a_model_catalog(self):
        def window(scope, minutes, left, reset):
            return {"scope": scope, "window_minutes": minutes, "remaining_percent": left,
                    "resets_at": "2026-12-" + reset + ":00Z" if reset else None,
                    "reset_inferred": not reset, "status": "known"}

        rows = [
            {"provider": "codex", "quota": {"available_reset_credits": 1, "buckets": [
                {"limit_id": "codex", "primary": {"remaining_percent": 18, "window_minutes": 300,
                                                   "resets_at_utc": "2026-12-13T00:03:00Z"},
                 "secondary": {"remaining_percent": 84, "window_minutes": 10080,
                               "resets_at_utc": "2026-12-19T06:44:00Z"}}]}},
            {"provider": "claude", "quota": {"windows": [window("all_models", 300, 85, "13T00:50"),
                                                          window("all_models", 10080, 97, "13T10:00")]}},
            {"provider": "grok", "quota": {"windows": [window("grok_models", 10080, 99, "16T17:30")]}},
            {"provider": "antigravity", "quota": {"windows": [
                window("antigravity_gemini", 10080, 58, "16T15:50"),
                window("antigravity_gemini", 300, 96, "13T03:22"),
                window("antigravity_third_party", 300, 100, None),
                window("antigravity_third_party", 10080, 12, "18T17:08")]}}]
        brief = runpy.run_path(str(CLI))["brief_summary"]({"providers": rows, "routing_by_task": by_task([])})
        for expected in ("codex 5h 18% until 2026-12-13 00:03Z, weekly 84% until 2026-12-19 06:44Z",
                         "reset credits 1", "claude 5h 85% until 2026-12-13 00:50Z, weekly 97%",
                         "grok weekly 99% until 2026-12-16 17:30Z",
                         "antigravity Gemini 5h 96% until 2026-12-13 03:22Z, weekly 58%",
                         "antigravity Claude/GPT 5h 100% (unstarted), weekly 12% until 2026-12-18 17:08Z"):
            self.assertIn(expected, brief)
        self.assertIn("routine none automatic", brief)
        self.assertEqual(len(brief.splitlines()), 1)

    def test_known_exhausted_quota_is_not_reported_as_unknown(self):
        candidate = {"provider": "codex", "remaining_percent": 0, "eligible": False,
                     "windows": [{"remaining_percent": 0, "resets_at": "2026-10-26T01:10:00Z"}]}
        brief = runpy.run_path(str(CLI))["brief_summary"]({
            "providers": [{"provider": "codex", "quota": {"windows": [
                {"scope": "all_models", "window_minutes": 300, **candidate["windows"][0]}]}}],
            "routing_by_task": by_task([candidate]),
        })
        self.assertIn("codex 5h 0% until 2026-10-26 01:10Z (no automatic route)", brief)
        self.assertIn("tiny none automatic", brief)
        self.assertNotIn("unknown", brief)

    def test_every_task_class_gets_its_own_suggestion(self):
        picks = {"routine": {"provider": "grok", "model_id": "grok-4.7"},
                 "review": {"provider": "codex", "model_id": "gpt-6.2-sol"}}
        brief = runpy.run_path(str(CLI))["brief_summary"]({
            "providers": [{"provider": "codex"}, {"provider": "grok"}],
            "routing_by_task": by_task([], picks),
        })
        self.assertIn("routine grok/grok-4.7", brief)
        self.assertIn("review codex/gpt-6.2-sol", brief)
        self.assertIn("substantial none automatic", brief)
        self.assertIn("native subagent", brief)
        self.assertEqual(len(brief.splitlines()), 1)

    def test_t3_sessions_are_told_their_dispatch_route(self):
        brief_summary = runpy.run_path(str(CLI))["brief_summary"]
        report = {"providers": [{"provider": "codex"}], "routing_by_task": by_task([])}
        self.assertNotIn("delegate_task", brief_summary(report))
        inside = brief_summary(report, inside_t3=True)
        self.assertIn("delegate_task", inside)
        self.assertIn("native", inside)
        self.assertIn("cursor", inside)
        self.assertIn("Grok models only", inside)
        self.assertNotIn("cursor", brief_summary(report))
        self.assertEqual(len(inside.splitlines()), 1)

    def test_unverified_higher_tier_route_leads_its_suggestion(self):
        brief = runpy.run_path(str(CLI))["brief_summary"]({
            "providers": [{"provider": "claude"}, {"provider": "grok"}],
            "routing_by_task": by_task([], {"routine": {"provider": "grok", "model_id": "grok-4.7"}},
                                       {"routine": {"provider": "claude", "model_id": "opus"}}),
        })
        self.assertIn("claude unknown (unverified routes only)", brief)
        self.assertIn("routine claude/opus (unverified), else grok/grok-4.7", brief)

    def test_provider_eligible_for_any_class_has_an_automatic_route(self):
        window = [{"remaining_percent": 80, "resets_at": "2026-10-26T01:10:00Z"}]
        def astra(eligible):
            return {"provider": "codex", "remaining_percent": 80, "eligible": eligible, "windows": window}
        routes = by_task([astra(False)])
        routes["aesthetic"]["candidates"] = [astra(True)]
        brief = runpy.run_path(str(CLI))["brief_summary"]({"providers": [{"provider": "codex"}], "routing_by_task": routes})
        self.assertNotIn("no automatic route", brief)

    def test_nonstandard_duration_and_stale_unstarted_status_are_visible(self):
        window = {"window_minutes": 120, "remaining_percent": 100, "reset_inferred": True,
                  "status": "stale", "name": "primary"}
        self.assertEqual(runpy.run_path(str(CLI))["brief_window"](window), "120m 100% (unstarted) (stale)")

    def test_worker_hooks_exit_silently_before_starting_probes(self):
        for guard in ("AGENT_DELEGATION_DEPTH", "AGENT_CAPACITY_BRIEF"):
            with self.subTest(guard=guard):
                env = dict(os.environ, **{guard: "1", "PATH": ""})
                result = subprocess.run([sys.executable, str(CLI), "--brief"], env=env,
                                        capture_output=True, text=True, timeout=10)
                self.assertEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "")
                self.assertEqual(result.stderr, "")


if __name__ == "__main__":
    unittest.main()
