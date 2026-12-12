"""Exercise actual deployment in an isolated destination without install scripts."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SURFACES = [
    ".claude/CLAUDE.md", ".codex/AGENTS.md",
    ".cursor/rules/general-guidelines.mdc", ".kiro/steering/general-guidelines.md",
]
TARGETS = SURFACES + [
    ".agents/DELEGATION-HINT.md", ".agents/DELEGATION.md", ".agents/DELEGATION-CLI.md",
    ".agents/skills/delegate/SKILL.md", ".cursor/rules/agentic-workflow.mdc",
    ".cursor/rules/open-brain.mdc", ".kiro/steering/checkpointing.md",
    ".kiro/steering/agentic-workflow.md", ".local/bin/agent-capacity",
    ".local/bin/agent-tools-update", ".local/bin/open-brain-mcp", ".local/lib/agent_capacity",
]


class ChezmoiApplyTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("chezmoi"), "chezmoi is required")
    def test_targeted_apply_is_idempotent_and_preserves_local_codex_guidance(self):
        with tempfile.TemporaryDirectory(prefix="agentic-apply-") as directory:
            base = Path(directory)
            target = base / "home"
            (target / ".codex").mkdir(parents=True)
            local = "Machine-local instruction to preserve.\n"
            (target / ".codex/AGENTS.md").write_text(local)
            command = [
                "chezmoi", "--source", str(ROOT), "--destination", str(target),
                "--persistent-state", str(base / "state"), "--cache", str(base / "cache"),
                "--refresh-externals=never", "apply", "--exclude=scripts", "--parent-dirs",
            ] + [str(target / name) for name in TARGETS]
            first = subprocess.run(command, capture_output=True, text=True, timeout=20)
            self.assertEqual(first.returncode, 0, first.stderr)
            before = {str(p.relative_to(target)): p.read_bytes()
                      for p in target.rglob("*") if p.is_file()}
            second = subprocess.run(command, capture_output=True, text=True, timeout=20)
            self.assertEqual(second.returncode, 0, second.stderr)
            after = {str(p.relative_to(target)): p.read_bytes()
                     for p in target.rglob("*") if p.is_file()}
            self.assertEqual(before, after)
            hint = (target / ".agents/DELEGATION-HINT.md").read_text().strip()
            for name in SURFACES:
                with self.subTest(surface=name):
                    rendered = (target / name).read_text()
                    self.assertEqual(rendered.count(hint), 1)
                    self.assertEqual(rendered.count("<!-- shared-delegation:start -->"), 1)
            self.assertIn(local, (target / ".codex/AGENTS.md").read_text())
            # Windows derives the exec bit from the file extension, not the mode.
            if os.name == "posix":
                self.assertTrue((target / ".local/bin/agent-tools-update").stat().st_mode & 0o111)
                self.assertTrue((target / ".local/bin/open-brain-mcp").stat().st_mode & 0o111)

    def test_only_the_agreed_targets_are_listed_for_deletion(self):
        listed = {line for line in (ROOT / ".chezmoiremove").read_text().splitlines()
                  if line and not line.startswith("#")}
        skills = ("resolving-merge-conflicts", "writing-great-skills", "find-skills", "open-brain-migrate")
        self.assertEqual(listed, {"AGENTS.md", ".local/lib/agent_capacity/cursor.py",
                                  ".agents/skills/teach/GLOSSARY-FORMAT.md"} | {
            f"{client}/skills/{skill}" for client in (".agents", ".claude", ".kiro") for skill in skills})

    @unittest.skipUnless(shutil.which("chezmoi"), "chezmoi is required")
    def test_apply_deletes_retired_targets_and_keeps_their_neighbours(self):
        with tempfile.TemporaryDirectory(prefix="agentic-apply-") as directory:
            base = Path(directory)
            target = base / "home"
            retired = [target / "AGENTS.md", target / ".agents/skills/find-skills/SKILL.md",
                       target / ".agents/skills/writing-great-skills/SKILL.md",
                       target / ".agents/skills/teach/GLOSSARY-FORMAT.md",
                       target / ".local/lib/agent_capacity/cursor.py"]
            kept = [target / ".agents/skills/no-mistakes/SKILL.md"]
            for path in retired + kept:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("left over\n")
            links = [target / client / "skills" / "find-skills" for client in (".claude", ".kiro")]
            for link in links:
                link.parent.mkdir(parents=True, exist_ok=True)
                link.symlink_to("../../.agents/skills/find-skills")
            result = subprocess.run([
                "chezmoi", "--source", str(ROOT), "--destination", str(target),
                "--persistent-state", str(base / "state"), "--cache", str(base / "cache"),
                "--refresh-externals=never", "--force", "apply", "--exclude=scripts",
                str(target / "AGENTS.md"), str(target / ".agents"), str(target / ".local/lib/agent_capacity"),
                str(target / ".claude/skills"), str(target / ".kiro/skills"),
            ], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            for path in retired + links:
                self.assertFalse(path.exists() or path.is_symlink(), path)
            self.assertFalse((target / ".agents/skills/find-skills").exists())
            for path in kept:
                self.assertTrue(path.exists(), path)
            self.assertTrue((target / ".agents/skills/delegate/SKILL.md").exists())
            self.assertTrue((target / ".kiro/skills/why").is_symlink())
            for client in (".claude", ".kiro"):
                link = target / client / "skills/visual-prototyping"
                self.assertEqual(link.resolve(), target.resolve() / ".agents/skills/visual-prototyping")
                skill = (link / "SKILL.md").read_text()
                for task in ("aesthetic", "reference", "webgl", "3d"):
                    self.assertIn("--task " + task, skill)
                self.assertIn("Three.js", skill)
                self.assertIn("GLB", (link / "threejs.md").read_text())
                self.assertTrue((link / "fal-balance").is_file())


if __name__ == "__main__":
    unittest.main()
