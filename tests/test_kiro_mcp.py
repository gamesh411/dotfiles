"""Machine-only Kiro MCP servers come from local chezmoi config, never from the repo."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import tomllib
import unittest


ROOT = Path(__file__).resolve().parents[1]
LOCAL = """[data.kiro.mcp_servers.internal]
  timeout = 20000
  type = "http"
  url = "https://internal.example.invalid/mcp"
"""


@unittest.skipUnless(shutil.which("chezmoi"), "chezmoi is required")
class KiroMcpTest(unittest.TestCase):
    def render(self, source, config, *flags):
        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "chezmoi.toml"
            path.write_text(config)
            return subprocess.run(
                ["chezmoi", "--config", str(path), "--source", str(ROOT),
                 "--persistent-state", str(Path(td) / "state"), "--cache", str(Path(td) / "cache"),
                 "execute-template", *flags, "--file", str(ROOT / source)],
                capture_output=True, text=True, check=True, timeout=20).stdout

    def servers(self, config):
        rendered = self.render("private_dot_kiro/private_settings/private_mcp.json.tmpl", config)
        return json.loads(rendered)["mcpServers"]

    def test_local_servers_are_added(self):
        servers = self.servers(LOCAL)
        self.assertEqual(servers["internal"], {
            "timeout": 20000, "type": "http", "url": "https://internal.example.invalid/mcp"})
        self.assertIn("open-brain", servers)

    def test_without_local_servers_only_shared_ones_render(self):
        self.assertNotIn("internal", self.servers(""))
        self.assertIn("exa", self.servers(""))

    def test_init_keeps_local_servers(self):
        regenerated = self.render(".chezmoi.toml.tmpl", LOCAL, "--init")
        self.assertEqual(tomllib.loads(regenerated), tomllib.loads(LOCAL))

    def test_init_without_local_servers_adds_no_data(self):
        self.assertNotIn("data", tomllib.loads(self.render(".chezmoi.toml.tmpl", "", "--init")))
