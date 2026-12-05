"""Every client starts Open Brain through one launcher that finds node itself."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import unittest


ROOT = Path(__file__).resolve().parents[1]
LAUNCHER = ROOT / "dot_local/bin/executable_open-brain-mcp"
FAKE_NODE = '#!/bin/sh\necho "$0"\nprintf "%s\\n" "$@"\n'


def run_modifier(script, text, home):
    return subprocess.run([sys.executable, str(ROOT / script)], input=text, text=True, check=True,
                          capture_output=True, env={**os.environ, "HOME": str(home)}).stdout


@unittest.skipUnless(os.name == "posix", "the launcher is a POSIX shell script")
class OpenBrainLauncherTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="open-brain-launcher-")
        self.addCleanup(self.directory.cleanup)
        self.home = Path(self.directory.name)
        self.launcher = (self.home / ".local/bin/open-brain-mcp").as_posix()
        self.direct_args = [(self.home / "projects/ai-brain" / part).as_posix()
                            for part in ("node_modules/tsx/dist/cli.mjs", "mcp/src/index.ts")]

    def node(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(FAKE_NODE)
        path.chmod(0o755)
        return path

    def launch(self, path):
        return subprocess.run(["/bin/sh", str(LAUNCHER)], capture_output=True, text=True,
                              env={"HOME": str(self.home), "PATH": path})

    def test_node_on_path_starts_the_server_from_the_checkout(self):
        node = self.node(self.home / "bin/node")
        result = self.launch(str(node.parent) + ":/usr/bin:/bin")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), [str(node)] + self.direct_args)

    def test_without_node_on_path_the_newest_nvm_install_is_used(self):
        for version in ("v9.11.2", "v24.12.0", "v24.2.1"):
            self.node(self.home / ".nvm/versions/node" / version / "bin/node")
        result = self.launch("/usr/bin:/bin")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines()[0],
                         str(self.home / ".nvm/versions/node/v24.12.0/bin/node"))

    def test_a_custom_nvm_dir_is_searched_instead_of_the_default(self):
        node = self.node(self.home / "tools/nvm/versions/node/v22.1.0/bin/node")
        self.node(self.home / ".nvm/versions/node/v24.12.0/bin/node")
        result = subprocess.run(["/bin/sh", str(LAUNCHER)], capture_output=True, text=True, env={
            "HOME": str(self.home), "PATH": "/usr/bin:/bin", "NVM_DIR": str(self.home / "tools/nvm")})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines()[0], str(node))

    def test_claude_config_names_the_launcher_and_keeps_other_state(self):
        claude = json.loads(run_modifier("modify_private_dot_claude.json.py",
                                         json.dumps({"numStartups": 7, "mcpServers": {"other": {"command": "x"}}}), self.home))
        self.assertEqual(claude["numStartups"], 7)
        self.assertEqual(claude["mcpServers"]["other"], {"command": "x"})
        self.assertEqual(claude["mcpServers"]["open-brain"], {
            "type": "stdio", "command": self.launcher, "args": [], "env": {"OPEN_BRAIN_CLIENT": "claude"}})

    def cursor(self, config):
        return run_modifier("dot_cursor/modify_private_mcp.json.py", config, self.home)

    def test_cursor_moves_only_the_entry_this_setup_used_to_write(self):
        index = (self.home / "projects/ai-brain/mcp/src/index.ts").as_posix()
        blender = {"command": "uvx", "args": ["blender-mcp"]}
        moved = json.loads(self.cursor(json.dumps({"mcpServers": {
            "blender": blender, "open-brain": {"command": "npx", "args": ["tsx", index], "env": {"KEEP": "1"}}}})))
        self.assertEqual(moved["mcpServers"], {
            "blender": blender, "open-brain": {"command": self.launcher, "args": [], "env": {"KEEP": "1"}}})
        seeded = json.loads(self.cursor(json.dumps({"mcpServers": {"blender": blender}})))
        self.assertEqual(seeded["mcpServers"]["open-brain"], {"command": self.launcher, "args": []})
        for own in ({"url": "https://example.test/mcp"}, {"command": "npx", "args": ["tsx", "/elsewhere/index.ts"]},
                    {"command": "/opt/wrapper", "args": []}):
            with self.subTest(entry=own):
                config = json.dumps({"mcpServers": {"open-brain": own}}, indent=4) + "\n"
                self.assertEqual(self.cursor(config), config)

    def test_cursor_rewrite_keeps_the_files_own_formatting(self):
        index = (self.home / "projects/ai-brain/mcp/src/index.ts").as_posix()
        config = json.dumps({"mcpServers": {"open-brain": {"command": "npx", "args": ["tsx", index]}}}, indent=4)
        rewritten = self.cursor(config)
        self.assertEqual(rewritten, json.dumps(
            {"mcpServers": {"open-brain": {"command": self.launcher, "args": []}}}, indent=4))

    def codex(self, text):
        return run_modifier("dot_codex/modify_private_config.toml.py", text, self.home)

    def test_codex_seed_and_pinned_node_entry_both_end_on_the_launcher(self):
        seeded = tomllib.loads(self.codex('model = "m"\n'))["mcp_servers"]["open-brain"]
        self.assertEqual((seeded["command"], seeded["args"]), (self.launcher, []))
        pinned = ('model = "m"\n\n[mcp_servers.open-brain]\n'
                  'command = "/somewhere/.nvm/versions/node/v24.12.0/bin/node"\n'
                  f'args = {json.dumps(self.direct_args)}\n\n'
                  '[mcp_servers.open-brain.env]\nOPEN_BRAIN_CLIENT = "codex"\n\n'
                  '[mcp_servers.exa]\nurl = "https://mcp.exa.ai/mcp"\n\n[desktop]\nsansFontSize = 14\n')
        migrated = self.codex(pinned)
        parsed = tomllib.loads(migrated)
        self.assertEqual(parsed["mcp_servers"]["open-brain"],
                         {"command": self.launcher, "args": [], "env": {"OPEN_BRAIN_CLIENT": "codex"}})
        self.assertEqual(parsed["desktop"], {"sansFontSize": 14})
        self.assertEqual(self.codex(migrated), migrated)

    def test_codex_migration_handles_a_multiline_args_array(self):
        pinned = ('[mcp_servers.open-brain]\ncommand = "/opt/node/bin/node"\nargs = [\n  '
                  + ",\n  ".join(json.dumps(arg) for arg in self.direct_args) + ',\n]\nstartup_timeout_sec = 30\n\n'
                  '[mcp_servers.exa]\nurl = "https://mcp.exa.ai/mcp"\n')
        entry = tomllib.loads(self.codex(pinned))["mcp_servers"]["open-brain"]
        self.assertEqual(entry, {"command": self.launcher, "args": [], "startup_timeout_sec": 30})

    def test_codex_migration_survives_a_home_path_outside_ascii(self):
        home = self.home / "Jos\u00e9 \\1"
        home.mkdir()
        args = [(home / "projects/ai-brain" / part).as_posix()
                for part in ("node_modules/tsx/dist/cli.mjs", "mcp/src/index.ts")]
        pinned = ('[mcp_servers.open-brain]\ncommand = "/opt/node/bin/node"\n'
                  f'args = {json.dumps(args, ensure_ascii=False)}\n\n[mcp_servers.exa]\nurl = "https://mcp.exa.ai/mcp"\n')
        migrated = run_modifier("dot_codex/modify_private_config.toml.py", pinned, home)
        self.assertEqual(tomllib.loads(migrated)["mcp_servers"]["open-brain"]["command"],
                         (home / ".local/bin/open-brain-mcp").as_posix())
        seeded = run_modifier("dot_codex/modify_private_config.toml.py", "", home)
        self.assertEqual(tomllib.loads(seeded)["mcp_servers"]["open-brain"]["cwd"], (home / "projects/ai-brain").as_posix())

    def test_codex_entry_the_user_wrote_differently_is_left_alone(self):
        custom = ('[mcp_servers.open-brain]\ncommand = "node"\nargs = ["/elsewhere/server.js"]\n\n'
                  '[mcp_servers.exa]\nurl = "https://mcp.exa.ai/mcp"\n')
        self.assertEqual(self.codex(custom), custom)


if __name__ == "__main__":
    unittest.main()
