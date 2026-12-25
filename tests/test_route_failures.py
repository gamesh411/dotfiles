"""A route that refused real work is skipped until its entry expires, then tried again."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "dot_local/bin/executable_agent-capacity"
sys.path.insert(0, str(ROOT / "dot_local/lib"))
sys.path.insert(0, str(ROOT / "tests"))
from agent_capacity import failures, routing  # noqa: E402
import test_capacity_routing as fixtures  # noqa: E402


class RouteFailuresTest(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.home = Path(home.name)
        patcher = patch.object(failures.Path, "home", return_value=self.home)
        patcher.start()
        self.addCleanup(patcher.stop)

    def pick(self, task, now, constrained=()):
        rows = [fixtures.provider(name, models, used=95 if name in constrained else 10) for name, models in fixtures.ALL]
        with patch.object(routing, "_now", return_value=fixtures.NOW):
            result = routing.recommendations({"providers": rows, "recent_failures": failures.active(now)}, task)
        return result["recommended"] and result["recommended"]["provider"], result

    def test_suspended_provider_is_skipped_then_retried(self):
        self.assertEqual(self.pick("tiny", 1000, ("codex",))[0], "grok")
        failures.record("grok", "grok-4.7", "access", 1000)
        chosen, result = self.pick("tiny", 1001, ("codex",))
        self.assertEqual(chosen, "claude")
        grok = next(c for c in result["candidates"] if c["provider"] == "grok")
        self.assertEqual(grok["reasons"], ["recent_failure"])
        self.assertEqual(self.pick("tiny", 1000 + failures.COOLDOWN_SECONDS["access"], ("codex",))[0], "grok")

    def test_clearing_restores_only_that_provider(self):
        failures.record("grok", None, "access", 1000)
        failures.record("codex", None, "limit", 1000)
        failures.clear("grok", 1001)
        self.assertEqual([row["provider"] for row in failures.active(1002)], ["codex"])

    def test_scope_follows_the_reason(self):
        def blocked(reason, failed, provider, model):
            return failures.blocks({"provider": "antigravity", "model": failed, "reason": reason}, provider, model)
        self.assertTrue(blocked("access", "gemini-4-neon", "antigravity", "claude-opus-5-5"))
        self.assertFalse(blocked("limit", "claude-opus-5-5", "antigravity", "gemini-4-neon"))
        self.assertTrue(blocked("limit", "claude-opus-5-5", "antigravity", "claude-sonnet-5-5"))
        self.assertFalse(blocked("error", "gemini-4-neon", "antigravity", "gemini-4-carbon"))
        self.assertFalse(blocked("access", "gemini-4-neon", "codex", "gpt-6-luna"))

    def test_classifies_real_messages(self):
        for text, reason in (("Error: Not signed in. To authenticate without a browser, run:", "access"),
                             ("Your subscription is not active", "access"), ("HTTP 402 Payment Required", "access"),
                             ("You've hit your usage limit. Upgrade your subscription", "limit"),
                             ("429 Too Many Requests", "limit"), ("stream disconnected", "error")):
            with self.subTest(text=text):
                self.assertEqual(failures.classify(text), reason)

    def test_unreadable_or_future_records_block_nothing(self):
        path = failures.failures_path()
        path.parent.mkdir(parents=True)
        for content in ("", "[]", '{"failures": 3}', '{"failures": [{"provider": "grok"}]}'):
            path.write_text(content)
            self.assertEqual(failures.active(), [])
        failures.record("grok", None, "access", 5000)
        self.assertEqual(failures.active(1000), [])

    def test_command_line_records_without_keeping_the_error_text(self):
        def run(*args, text=""):
            return subprocess.run([sys.executable, "-B", str(CLI), *args], input=text, text=True, capture_output=True,
                                  env={**os.environ, "HOME": str(self.home)})
        done = run("--record-failure", "cursor/grok-4.7", "--failure-reason", "auto", text="Not signed in: someone@example.com")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("Skipping grok/grok-4.7 (access) until ", done.stdout)
        stored = failures.failures_path().read_text()
        self.assertNotIn("example.com", stored)
        self.assertEqual(json.loads(stored)["failures"][0]["reason"], "access")
        self.assertEqual(run("--clear-failure", "grok").returncode, 0)
        self.assertEqual(failures.active(), [])
        self.assertEqual(run("--record-failure", "kiro").returncode, 2)


if __name__ == "__main__":
    unittest.main()
