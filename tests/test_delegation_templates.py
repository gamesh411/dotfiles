import re
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
HINT_PATH = ROOT / ".chezmoitemplates" / "delegation-hint.md"
SURFACES = [
    "dot_agents/DELEGATION-HINT.md.tmpl",
    "dot_claude/CLAUDE.md.tmpl",
    "dot_gemini/GEMINI.md.tmpl",
    "dot_cursor/rules/general-guidelines.mdc.tmpl",
    "private_dot_kiro/steering/general-guidelines.md.tmpl",
]
SKILLS = ROOT / "dot_agents" / "skills"


def frontmatter(text):
    """Top-level scalar keys of the leading block; comments and nested lines are not keys."""
    lines = text.splitlines()
    assert lines[:1] == ["---"], "missing frontmatter"
    values = {}
    for line in lines[1:lines.index("---", 1)]:
        if not line or line.startswith((" ", "\t", "#")):
            continue
        key, separator, value = line.partition(":")
        if separator:
            values[key] = value.strip()
    return values


class DelegationTemplatesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.chezmoi = shutil.which("chezmoi")
        if cls.chezmoi is None:
            raise unittest.SkipTest("chezmoi is required to verify rendered instruction output")

    def render(self, source):
        assert self.chezmoi is not None
        with tempfile.TemporaryDirectory() as td:
            return subprocess.run([
                self.chezmoi, "--source", str(ROOT), "--persistent-state", str(Path(td) / "state"),
                "--cache", str(Path(td) / "cache"), "execute-template", "--file", str(ROOT / source),
            ], check=True, text=True, capture_output=True).stdout

    def test_native_instruction_surfaces_render_same_hint(self):
        hint = HINT_PATH.read_text().rstrip()
        self.assertIn("Grok Build", hint)
        self.assertIn("Grok models only", hint)
        self.assertIn("T3 Code", hint)
        self.assertNotIn("Codex, Cursor", hint)
        for source in SURFACES:
            with self.subTest(source=source):
                rendered = self.render(source)
                self.assertEqual(rendered.count(hint), 1)
                self.assertEqual(rendered.count("<!-- shared-delegation:start -->"), 1)
                self.assertEqual(rendered.count("<!-- shared-delegation:end -->"), 1)
                self.assertIn("AGENT_DELEGATION_DEPTH=1", rendered)
                self.assertIn("DELEGATED_WORKER", rendered)
                self.assertLess(rendered.index(hint), len(rendered) // 2)
        cursor = frontmatter(self.render("dot_cursor/rules/general-guidelines.mdc.tmpl"))
        self.assertEqual(cursor["alwaysApply"], "true")
        self.assertTrue(cursor["description"])
        kiro = frontmatter(self.render("private_dot_kiro/steering/general-guidelines.md.tmpl"))
        self.assertEqual(kiro["inclusion"], "always")

    def codex_instructions(self, local=""):
        with tempfile.TemporaryDirectory() as td:
            script = Path(td) / "modify.py"
            script.write_text(self.render("dot_codex/modify_AGENTS.md.py.tmpl"))
            return subprocess.run(["python3", str(script)], input=local, text=True, check=True, capture_output=True).stdout

    def test_every_client_receives_the_same_guideline_sections(self):
        claude = self.render("dot_claude/CLAUDE.md.tmpl")
        antigravity = self.render("dot_gemini/GEMINI.md.tmpl")
        codex = self.codex_instructions()
        cursor = "".join(self.render("dot_cursor/rules/" + name) for name in (
            "general-guidelines.mdc.tmpl", "open-brain.mdc.tmpl", "agentic-workflow.mdc.tmpl"))
        kiro = "".join(self.render("private_dot_kiro/steering/" + name) for name in (
            "general-guidelines.md.tmpl", "checkpointing.md.tmpl", "agentic-workflow.md.tmpl"))
        # One sentence from each shared section, so a client that drops a section fails here.
        for sentence in (
            "Never use the em dash character (U+2014).",
            "Search **before** you form a plan on an unfamiliar project, not after you get stuck.",
            "Read the surrounding code before editing it.",
            "One task, one thread: this loop covers most work.",
            "Use Three.js first for interactive 3D on the web.",
        ):
            for client, text in (("claude", claude), ("antigravity", antigravity), ("codex", codex),
                                 ("cursor", cursor), ("kiro", kiro)):
                with self.subTest(client=client, sentence=sentence):
                    self.assertEqual(text.count(sentence), 1)

    def test_no_instruction_surface_contains_the_em_dash_it_forbids(self):
        sources = [path for path in ROOT.rglob("*.tmpl") if ".git" not in path.parts and "nvim" not in path.parts]
        sources += list((ROOT / ".chezmoitemplates").iterdir())
        for path in sources:
            with self.subTest(source=str(path.relative_to(ROOT))):
                self.assertNotIn("\u2014", path.read_text())

    def test_codex_instructions_fit_the_project_doc_limit(self):
        # Codex truncates combined instructions at 32 KiB by default.
        self.assertLess(len(self.codex_instructions().encode()), 24 * 1024)

    def test_antigravity_rules_fit_the_rule_size_limit(self):
        # agy cuts a rule file's ending off past 24 KB, silently.
        self.assertLess(len(self.render("dot_gemini/GEMINI.md.tmpl").encode()), 20 * 1024)

    def test_workflow_asks_agents_only_for_skills_they_can_invoke(self):
        workflow = (ROOT / ".chezmoitemplates" / "guidelines-workflow.md").read_text()

        def user_only(name):
            return "disable-model-invocation: true" in (SKILLS / name / "SKILL.md").read_text()

        named = {name for name in re.findall(r"(?<!/)`([a-z][a-z-]+)`", workflow) if (SKILLS / name).is_dir()}
        self.assertTrue({"why", "grilling", "tdd", "code-review", "pr", "babysit"} <= named)
        for name in named:
            with self.subTest(skill=name):
                self.assertFalse(user_only(name))
        commands = set(re.findall(r"`/([a-z][a-z-]+)`", workflow))
        self.assertEqual(commands, {"grill-with-docs", "to-spec", "to-tickets", "implement", "implement-spec"})
        for name in commands:
            with self.subTest(command=name):
                self.assertTrue(user_only(name))
        self.assertIn("the user starts each step", workflow)

    def test_frontmatter_model_ignores_commented_and_nested_keys(self):
        self.assertEqual(frontmatter("---\n# alwaysApply: true\nmeta:\n  alwaysApply: true\n---\nalwaysApply: true\n"),
                         {"meta": ""})

    def test_codex_modifier_renders_idempotently_and_keeps_local_text(self):
        with tempfile.TemporaryDirectory() as td:
            script = Path(td) / "modify.py"
            script.write_text(self.render("dot_codex/modify_AGENTS.md.py.tmpl"))
            local = "# Machine local\nKeep this exact text.\n"
            first = subprocess.run(["python3", str(script)], input=local, text=True, check=True, capture_output=True).stdout
            second = subprocess.run(["python3", str(script)], input=first, text=True, check=True, capture_output=True).stdout
            self.assertEqual(first, second)
            self.assertTrue(first.startswith(HINT_PATH.read_text().rstrip() + "\n\n"))
            self.assertIn(local, first)
            self.assertEqual(first.count("<!-- shared-delegation:start -->"), 1)
            self.assertEqual(first.count("<!-- shared-guidelines:start -->"), 1)
            self.assertLess(first.index("<!-- shared-guidelines:end -->"), first.index(local))
            self.assertIn("AGENT_DELEGATION_DEPTH=1", first)

    def test_codex_modifier_leaves_markers_quoted_in_local_text_alone(self):
        fence = "`" * 3
        local = ("Local documentation:\n" + fence + "md\n<!-- shared-guidelines:start -->\nKEEP: project policy\n"
                 "<!-- shared-guidelines:end -->\n" + fence + "\n")
        first = self.codex_instructions(local)
        self.assertIn(local, first)
        self.assertEqual(self.codex_instructions(first), first)
        self.assertEqual(first.count("One task, one thread: this loop covers most work."), 1)

    def test_codex_modifier_rejects_malformed_markers(self):
        with tempfile.TemporaryDirectory() as td:
            script = Path(td) / "modify.py"
            script.write_text(self.render("dot_codex/modify_AGENTS.md.py.tmpl"))
            for value in ("<!-- shared-delegation:start -->\nonly start\n", "<!-- shared-delegation:start -->\na\n<!-- shared-delegation:start -->\nb\n<!-- shared-delegation:end -->\n"):
                result = subprocess.run(["python3", str(script)], input=value, text=True, capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Expected exactly one managed delegation section", result.stderr)
            result = subprocess.run(["python3", str(script)], input="<!-- shared-guidelines:start -->\nonly start\n", text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Expected exactly one managed guidelines section", result.stderr)


if __name__ == "__main__":
    unittest.main()
