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

    def test_claude_and_cursor_configs_name_the_launcher_and_keep_other_state(self):
        claude = json.loads(run_modifier("modify_private_dot_claude.json.py",
                                         json.dumps({"numStartups": 7, "mcpServers": {"other": {"command": "x"}}}), self.home))
        self.assertEqual(claude["numStartups"], 7)
        self.assertEqual(claude["mcpServers"]["other"], {"command": "x"})
        self.assertEqual(claude["mcpServers"]["open-brain"], {
            "type": "stdio", "command": self.launcher, "args": [], "env": {"OPEN_BRAIN_CLIENT": "claude"}})
        cursor = json.loads(run_modifier("dot_cursor/modify_private_mcp.json.py", json.dumps({"mcpServers": {
            "blender": {"command": "uvx", "args": ["blender-mcp"]},
            "open-brain": {"command": "npx", "args": ["tsx", "index.ts"], "env": {"KEEP": "1"}}}}), self.home))
        self.assertEqual(cursor["mcpServers"]["blender"], {"command": "uvx", "args": ["blender-mcp"]})
        self.assertEqual(cursor["mcpServers"]["open-brain"],
                         {"command": self.launcher, "args": [], "env": {"KEEP": "1"}})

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

    def test_codex_entry_the_user_wrote_differently_is_left_alone(self):
        custom = ('[mcp_servers.open-brain]\ncommand = "node"\nargs = ["/elsewhere/server.js"]\n\n'
                  '[mcp_servers.exa]\nurl = "https://mcp.exa.ai/mcp"\n')
        self.assertEqual(self.codex(custom), custom)


if __name__ == "__main__":
    unittest.main()
