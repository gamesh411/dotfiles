"""Routing follows the user's quality tiers, then spare capacity, from live catalog entries."""
from datetime import datetime, timedelta, timezone
import importlib.util
from pathlib import Path
import sys
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "dot_local/lib"))
SPEC = importlib.util.spec_from_file_location("capacity_routing", ROOT / "dot_local/lib/agent_capacity/routing.py")
assert SPEC is not None and SPEC.loader is not None
routing = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(routing)
NOW = datetime(2026, 10, 25, tzinfo=timezone.utc)
GROK = "grok-4.7"


def provider(name, models, used=10):
    window = {"status": "known", "used_percent": used, "remaining_percent": 100 - used,
              "resets_at": (NOW + timedelta(days=1)).isoformat()}
    quota: dict = {"status": "ok", "observed_at": NOW.isoformat(), "source": "fixture"}
    if name == "codex":
        quota["buckets"] = [{"limit_id": "codex", "primary": {**window, "resets_at_utc": window["resets_at"]}}]
    elif name == "grok":
        quota.update(usage_account_matches_cli=True, windows=[{**window, "name": "grok_models", "scope": "grok_models"}])
    else:
        quota.update(usage_account_matches_cli=True, windows=[{**window, "name": "seven_day", "scope": "all_models"}])
    return {"provider": name, "status": "ok", "checked_at": NOW.isoformat(), "auth": {"status": "authenticated"},
            "models": {"status": "ok", "reasoning_effort_flag": name == "grok", "entries": [{"id": m} for m in models], "observed_at": NOW.isoformat()},
            "quota": quota}


ALL = [("codex", ["gpt-6-luna", "gpt-6.1-terra", "gpt-6.2-sol", "gpt-6.2-astra"]),
       ("grok", [GROK]),
       ("claude", ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5", "claude-fable-5-1"])]


class TaskPreferenceTest(unittest.TestCase):
    def recommend(self, task, constrained=()):
        rows = [provider(name, models, used=95 if name in constrained else 10) for name, models in ALL]
        with patch.object(routing, "_now", return_value=NOW):
            chosen = routing.recommendations({"providers": rows}, task)["recommended"]
        return (chosen["provider"], chosen["family"]) if chosen else None

    def test_each_task_class_gets_its_preferred_route(self):
        # Older Codex catalogs retain their previous fallbacks.
        expected = {"tiny": ("codex", "luna"), "routine": ("claude", "opus"),
                    "substantial": ("claude", "opus"), "review": ("codex", "sol"),
                    "research": ("codex", "sol"), "computer_use": ("codex", "sol"),
                    "aesthetic": ("claude", "opus"), "3d": ("claude", "opus"),
                    "reference": ("claude", "opus"), "webgl": ("claude", "fable"),
                    # Neon leads these; without Antigravity the next tier's Claude takes them.
                    "writing": ("claude", "opus"), "performance": ("claude", "opus")}
        self.assertEqual(set(expected), set(routing.TASKS))
        for task, route in expected.items():
            with self.subTest(task=task):
                self.assertEqual(self.recommend(task), route)

    def test_backups_take_over_when_the_preferred_pool_is_constrained(self):
        self.assertEqual(self.recommend("routine", constrained=("claude",)), ("codex", "terra"))
        self.assertEqual(self.recommend("substantial", constrained=("claude",)), ("codex", "sol"))
        self.assertEqual(self.recommend("aesthetic", constrained=("claude",)), ("codex", "legacy_astra"))
        self.assertEqual(self.recommend("review", constrained=("codex",)), ("claude", "opus"))
        self.assertEqual(self.recommend("research", constrained=("codex",)), ("grok", "grok"))
        self.assertEqual(self.recommend("tiny", constrained=("codex",)), ("grok", "grok"))

    def test_computer_use_only_goes_to_codex(self):
        self.assertIsNone(self.recommend("computer_use", constrained=("codex",)))

    def test_non_code_work_reaches_claude_only_as_a_fallback(self):
        for task in ("tiny", "review", "research", "computer_use", "writing"):
            with self.subTest(task=task):
                # Antigravity serves Claude models too, so the family is what counts.
                self.assertFalse({family for _, family in routing.TIERS[task][0]} & set(routing.CLAUDE_FAMILIES))

    def test_grok_ranks_where_haiku_does_except_on_tiny_work(self):
        # The user rates Grok as Haiku-class but wants Grok Build used, so it
        # shares Codex's top tier for tiny work and spare capacity decides.
        for task, tiers in routing.TIERS.items():
            with self.subTest(task=task):
                grok = [i for i, tier in enumerate(tiers) if ("grok", "grok") in tier]
                haiku = [i for i, tier in enumerate(tiers) if ("claude", "haiku") in tier]
                if task == "tiny":
                    self.assertEqual(grok, [0])
                    self.assertIn(("codex", "luna"), tiers[0])
                    self.assertGreater(haiku[0], 0)
                else:
                    self.assertEqual(grok, haiku)

    def test_opus_precedes_sonnet_wherever_both_are_ranked(self):
        for task, order in routing.ORDERS.items():
            if ("claude", "sonnet") in order:
                with self.subTest(task=task):
                    self.assertLess(order.index(("claude", "opus")), order.index(("claude", "sonnet")))

    def test_every_ranked_route_sits_in_exactly_one_quality_tier(self):
        for task, tiers in routing.TIERS.items():
            with self.subTest(task=task):
                flat = [route for tier in tiers for route in tier]
                self.assertEqual(flat, routing.ORDERS[task])
                self.assertEqual(len(flat), len(set(flat)))

    def test_astra_63_can_handle_every_task(self):
        for task in routing.TASKS:
            with self.subTest(task=task), patch.object(routing, "_now", return_value=NOW):
                rows = [provider("codex", ["gpt-6-astra", "gpt-6.2-astra", "gpt-6.3-astra"])]
                chosen = routing.recommendations({"providers": rows}, task)["recommended"]
                self.assertEqual(chosen["model_id"], "gpt-6.3-astra")
                self.assertEqual(chosen["quality_tier"], 1 if task == "reference" else 0)
                self.assertEqual(chosen["service_tier"], "default")

    def test_visual_routes_choose_quality_then_spare_capacity(self):
        day = timedelta(days=1)
        rows = [paced("codex", ["gpt-6.3-astra"], 40, day, 7 * day),
                paced("claude", ["claude-opus-5-5", "claude-fable-5-2"], 80, day, 7 * day),
                paced("antigravity", ["gemini-4-neon"], 95, day, 7 * day)]
        rows[-1]["quota"]["windows"][0]["scope"] = "antigravity_gemini"
        for task, family in {"aesthetic": "opus", "reference": "neon", "webgl": "fable", "3d": "opus"}.items():
            with self.subTest(task=task), patch.object(routing, "_now", return_value=NOW):
                pick = routing.recommendations({"providers": rows}, task)["recommended"]
                self.assertEqual(pick["family"], family)

    def test_3d_prefers_astra_over_a_less_suitable_idle_pool(self):
        rows = [provider("codex", ["gpt-6.3-astra"], used=75), provider("claude", ["claude-fable-5-2"])]
        with patch.object(routing, "_now", return_value=NOW):
            self.assertEqual(routing.recommendations({"providers": rows}, "3d")["recommended"]["model_id"],
                             "gpt-6.3-astra")

    def test_astra_specific_limit_preserves_the_shared_pool_for_sol(self):
        row = provider("codex", ["gpt-6.3-astra", "gpt-6.2-sol"])
        row["quota"]["buckets"].append({"limit_id": "astra", "normal_model_slug": "gpt-6.3-astra",
            "primary": {"used_percent": 96, "remaining_percent": 4,
                        "resets_at_utc": (NOW + timedelta(hours=2)).isoformat()}})
        with patch.object(routing, "_now", return_value=NOW):
            result = routing.recommendations({"providers": [row]}, "review")
        self.assertEqual(result["recommended"]["model_id"], "gpt-6.2-sol")
        self.assertIsNone(result["preferred_unverified"])

    def test_unknown_task_is_rejected(self):
        with self.assertRaises(ValueError):
            routing.recommendations({"providers": []}, "huge")


def paced(name, models, remaining, left, length):
    """A provider whose only window has `remaining`% left with `left` of a `length` window to go."""
    row = provider(name, models, used=100 - remaining)
    reset = (NOW + left).isoformat()
    minutes = length.total_seconds() / 60
    if name == "codex":
        row["quota"]["buckets"][0]["primary"].update(resets_at_utc=reset, window_minutes=minutes)
    else:
        row["quota"]["windows"][0].update(resets_at=reset, window_minutes=minutes)
    return row


WEEK, MONTH = timedelta(days=7), timedelta(days=30)


class SpareCapacityTest(unittest.TestCase):
    """Quality tiers come first; within a tier the allowance most likely to reset unused wins."""

    def recommend(self, task, rows):
        with patch.object(routing, "_now", return_value=NOW):
            result = routing.recommendations({"providers": rows}, task)
        return result, (result["recommended"]["provider"], result["recommended"]["family"])

    def test_underused_pool_wins_within_a_tier(self):
        # Codex is a little ahead of pace; Grok Build has barely been touched this cycle.
        rows = [paced("codex", ["gpt-6-luna"], 36, timedelta(days=2), WEEK),
                paced("grok", [GROK], 100, timedelta(days=20), MONTH)]
        result, route = self.recommend("tiny", rows)
        self.assertEqual(route, ("grok", "grok"))
        slack = {c["provider"]: c["slack_percent"] for c in result["candidates"]}
        self.assertAlmostEqual(slack["codex"], 36 - 100 * 2 / 7)
        self.assertAlmostEqual(slack["grok"], 100 - 100 * 20 / 30)

    def test_estimated_cost_only_breaks_close_measured_ties(self):
        # Both routes round to 40 points ahead of pace. Hundredths of a point
        # are below the precision of the observed Codex usage counter.
        codex = paced("codex", ["gpt-6.3-astra"], 90, WEEK / 2, WEEK)
        claude = paced("claude", ["claude-opus-5-5"], 90.1, WEEK / 2, WEEK)
        result, route = self.recommend("routine", [claude, codex])
        self.assertEqual(route, ("codex", "astra"))
        self.assertEqual(result["recommended"]["estimated_cost"], "standard")
        self.assertEqual(result["recommended"]["slack_percent"], 40)
        claude = paced("claude", ["claude-opus-5-5"], 92, WEEK / 2, WEEK)
        self.assertEqual(self.recommend("routine", [claude, codex])[1], ("claude", "opus"))

    def test_astra_and_neon_follow_their_own_pace_for_writing(self):
        for remaining, expected in ((95, "astra"), (80, "neon")):
            codex = paced("codex", ["gpt-6.3-astra"], remaining, WEEK / 2, WEEK)
            agy = paced("antigravity", ["gemini-4-neon-medium"], 90, WEEK / 2, WEEK)
            agy["quota"]["windows"][0]["scope"] = "antigravity_gemini"
            self.assertEqual(self.recommend("writing", [codex, agy])[1][1], expected)

    def test_tiny_work_spares_astra_on_the_same_codex_pool(self):
        row = paced("codex", ["gpt-6.3-astra", "gpt-6-luna"], 70, WEEK / 2, WEEK)
        self.assertEqual(self.recommend("tiny", [row])[1], ("codex", "luna"))

    def test_pool_about_to_reset_with_allowance_left_wins(self):
        rows = [paced("codex", ["gpt-6-luna"], 90, timedelta(days=1), WEEK),
                paced("grok", [GROK], 50, timedelta(days=25), MONTH)]
        self.assertEqual(self.recommend("tiny", rows)[1], ("codex", "luna"))

    def test_spare_capacity_never_lifts_a_lower_quality_tier(self):
        rows = [paced("codex", ["gpt-6.2-sol"], 20, timedelta(days=1), WEEK),
                paced("grok", [GROK], 100, timedelta(days=1), MONTH)]
        self.assertEqual(self.recommend("research", rows)[1], ("codex", "sol"))
        rows = [paced("claude", ["claude-opus-5-5"], 20, timedelta(days=1), WEEK),
                paced("grok", [GROK], 100, timedelta(days=1), MONTH)]
        self.assertEqual(self.recommend("routine", rows)[1], ("claude", "opus"))

    def test_unmeasured_higher_tier_still_outranks_measured_lower_tier(self):
        rows = [provider("claude", ["claude-opus-5-5"]), paced("grok", [GROK], 100, timedelta(days=1), MONTH)]
        result, route = self.recommend("routine", rows)
        self.assertEqual(route, ("claude", "opus"))
        self.assertIsNone(result["recommended"]["slack_percent"])

    def test_inconsistent_window_length_gives_no_slack(self):
        # A reset further away than the window is long is bad data, not spare capacity.
        row = paced("codex", ["gpt-6.1-terra"], 100, timedelta(days=8), WEEK)
        result, _ = self.recommend("routine", [row])
        self.assertIsNone(result["recommended"]["slack_percent"])

    def test_the_tightest_window_decides_a_pools_slack(self):
        row = paced("codex", ["gpt-6.1-terra"], 90, timedelta(days=1), WEEK)
        row["quota"]["buckets"][0]["secondary"] = {"used_percent": 70, "remaining_percent": 30,
                                                    "resets_at_utc": (NOW + timedelta(days=6)).isoformat(),
                                                    "window_minutes": WEEK.total_seconds() / 60}
        result, _ = self.recommend("routine", [row])
        self.assertAlmostEqual(result["recommended"]["slack_percent"], 30 - 100 * 6 / 7)

    def test_measured_slack_ranks_first_then_listed_order(self):
        rows = [provider("codex", ["gpt-6-luna"]), paced("grok", [GROK], 50, timedelta(days=6), WEEK)]
        result, route = self.recommend("tiny", rows)
        self.assertEqual(route, ("grok", "grok"))
        codex = next(c for c in result["candidates"] if c["provider"] == "codex")
        self.assertIsNone(codex["slack_percent"])
        rows = [provider("codex", ["gpt-6-luna"]), provider("grok", [GROK])]
        self.assertEqual(self.recommend("tiny", rows)[1], ("codex", "luna"))


class UnverifiedPreferredRouteTest(unittest.TestCase):
    """Claude quota is often unmeasured; that must not silently drop code work a tier."""

    def run_routine(self, claude):
        rows = [claude, provider("grok", [GROK])]
        with patch.object(routing, "_now", return_value=NOW):
            return routing.recommendations({"providers": rows}, "routine")

    def test_stale_higher_tier_route_is_surfaced_beside_the_verified_pick(self):
        claude = provider("claude", ["claude-opus-5-5"])
        claude["quota"]["observed_at"] = (NOW - timedelta(hours=20)).isoformat()
        result = self.run_routine(claude)
        self.assertEqual(result["recommended"]["provider"], "grok")
        self.assertEqual(result["preferred_unverified"]["family"], "opus")
        self.assertIn("quota_stale", result["preferred_unverified"]["reasons"])

    def test_known_exhaustion_is_not_an_unverified_preference(self):
        result = self.run_routine(provider("claude", ["claude-opus-5-5"], used=100))
        self.assertEqual(result["recommended"]["provider"], "grok")
        self.assertIsNone(result["preferred_unverified"])

    def test_stale_record_showing_exhaustion_is_not_an_unverified_preference(self):
        for used in (100, 90):
            with self.subTest(used=used):
                claude = provider("claude", ["claude-opus-5-5"], used=used)
                claude["quota"]["observed_at"] = (NOW - timedelta(hours=2)).isoformat()
                claude["quota"]["windows"][0]["status"] = "stale"
                result = self.run_routine(claude)
                self.assertEqual(result["recommended"]["provider"], "grok")
                self.assertIsNone(result["preferred_unverified"])

    def test_stale_record_with_headroom_is_still_surfaced(self):
        claude = provider("claude", ["claude-opus-5-5"], used=40)
        claude["quota"]["observed_at"] = (NOW - timedelta(hours=2)).isoformat()
        claude["quota"]["windows"][0]["status"] = "stale"
        self.assertEqual(self.run_routine(claude)["preferred_unverified"]["family"], "opus")

    def test_claude_without_any_quota_data_is_surfaced(self):
        # What collect() reports before any cache or statusline record exists.
        claude = provider("claude", ["claude-opus-5-5"])
        claude["quota"] = {"status": "unknown", "observed_at": NOW.isoformat(), "windows": [],
                           "usage_account_matches_cli": False, "error": "native_usage_cache_unavailable"}
        result = self.run_routine(claude)
        self.assertEqual(result["recommended"]["provider"], "grok")
        self.assertEqual(result["preferred_unverified"]["family"], "opus")
        self.assertIn("model_quota_missing", result["preferred_unverified"]["reasons"])

    def test_unknown_scope_window_is_still_surfaced(self):
        claude = provider("claude", ["claude-opus-5-5"])
        claude["quota"]["observed_at"] = (NOW - timedelta(hours=2)).isoformat()
        claude["quota"]["windows"].append({"name": "seven_day_oauth_apps", "scope": "oauth_apps_unknown_applicability",
                                           "status": "known", "used_percent": 10, "remaining_percent": 90,
                                           "resets_at": (NOW + timedelta(days=1)).isoformat()})
        result = self.run_routine(claude)
        self.assertEqual(result["preferred_unverified"]["family"], "opus")
        self.assertIn("quota_scope_applicability_unknown", result["preferred_unverified"]["reasons"])

    def test_constrained_unknown_scope_window_blocks_the_unverified_preference(self):
        for used in (100, 90):
            with self.subTest(used=used):
                claude = provider("claude", ["claude-opus-5-5"])
                claude["quota"]["windows"].append({"name": "seven_day_oauth_apps", "scope": "oauth_apps_unknown_applicability",
                                                   "status": "known", "used_percent": used, "remaining_percent": 100 - used,
                                                   "resets_at": (NOW + timedelta(days=1)).isoformat()})
                result = self.run_routine(claude)
                self.assertEqual(result["recommended"]["provider"], "grok")
                self.assertIsNone(result["preferred_unverified"])

    def test_auth_or_provider_override_is_never_surfaced(self):
        # What collect() reports when Claude would bill metered API usage instead of the subscription.
        for error in ("native_auth_override_unsupported", "native_provider_override_unsupported"):
            with self.subTest(error=error):
                claude = provider("claude", ["claude-opus-5-5"])
                claude["quota"] = {"status": "unknown", "observed_at": NOW.isoformat(), "windows": [],
                                   "usage_account_matches_cli": False, "reason": error}
                result = self.run_routine(claude)
                self.assertEqual(result["recommended"]["provider"], "grok")
                self.assertIsNone(result["preferred_unverified"])

    def test_grok_endpoint_or_stored_credential_override_is_never_surfaced(self):
        for reason in ("auth_or_endpoint_override", "stored_auth_override"):
            with self.subTest(reason=reason):
                grok_row = provider("grok", [GROK])
                grok_row["quota"] = {"status": "unknown", "observed_at": NOW.isoformat(), "windows": [],
                                       "usage_account_matches_cli": None, "reason": reason}
                codex_row = provider("codex", ["gpt-6-luna"], used=100)
                with patch.object(routing, "_now", return_value=NOW):
                    result = routing.recommendations({"providers": [grok_row, codex_row]}, "tiny")
                grok = next(c for c in result["candidates"] if c["provider"] == "grok")
                self.assertIn("quota_source_override", grok["reasons"])
                self.assertIsNone(result["recommended"])
                self.assertIsNone(result["preferred_unverified"])

    def test_exhausted_window_of_another_model_id_does_not_block_opus(self):
        # A weekly_scoped row with a machine ID but no display name still names its model.
        claude = provider("claude", ["claude-opus-5-5", "claude-fable-5-2"])
        claude["quota"]["observed_at"] = (NOW - timedelta(hours=2)).isoformat()
        claude["quota"]["windows"].append({"name": "weekly_scoped_0", "scope": "unknown_model",
                                           "model_id": "claude-fable-5-2", "status": "known",
                                           "used_percent": 100, "remaining_percent": 0,
                                           "resets_at": (NOW + timedelta(days=1)).isoformat()})
        result = self.run_routine(claude)
        self.assertEqual(result["preferred_unverified"]["model_id"], "claude-opus-5-5")
        fable = next(c for c in result["candidates"] if c["model_id"] == "claude-fable-5-2")
        self.assertIn("quota_exhausted", fable["reasons"])
        self.assertNotIn("quota_scope_applicability_unknown", fable["reasons"])

    def test_mismatched_grok_account_is_never_surfaced(self):
        grok_row = provider("grok", [GROK])
        grok_row["quota"] = {"status": "unknown", "observed_at": NOW.isoformat(), "windows": [],
                               "usage_account_matches_cli": False, "reason": "usage_account_mismatch"}
        rows = [grok_row, provider("claude", ["claude-sonnet-5-5"])]
        with patch.object(routing, "_now", return_value=NOW):
            result = routing.recommendations({"providers": rows}, "routine")
        self.assertEqual(result["recommended"]["family"], "sonnet")
        self.assertNotEqual(result["preferred_unverified"]["provider"], "grok")
        grok = next(c for c in result["candidates"] if c["provider"] == "grok")
        self.assertIn("usage_account_mismatch", grok["reasons"])

    def test_verified_pick_in_the_top_tier_needs_no_unverified_hint(self):
        result = self.run_routine(provider("claude", ["claude-opus-5-5"]))
        self.assertEqual(result["recommended"]["family"], "opus")
        self.assertIsNone(result["preferred_unverified"])


if __name__ == "__main__":
    unittest.main()
