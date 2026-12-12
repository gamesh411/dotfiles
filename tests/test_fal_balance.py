"""Offline checks for the balance helper shipped with visual-prototyping."""
import contextlib
from http.client import HTTPMessage
import io
import os
from pathlib import Path
import runpy
import sys
import unittest
from unittest.mock import patch
import urllib.error
import urllib.request


HELPER = Path(__file__).resolve().parents[1] / "dot_agents/skills/visual-prototyping/executable_fal-balance"


class BalanceTest(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.dict(os.environ, {"FAL_KEY": "fixture"}))
        self.urlopen = self.enterContext(patch.object(urllib.request, "urlopen"))
        self.main = runpy.run_path(str(HELPER))["main"]

    def test_request_limits_authorization_to_the_billing_endpoint(self):
        self.urlopen.return_value = io.BytesIO(b'{"credits":{"current_balance":2.5,"currency":"USD"}}')
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.main()
        self.assertEqual(out.getvalue(), "2.50 USD\n")
        request = self.urlopen.call_args.args[0]
        self.assertEqual(request.get_header("Authorization"), "Key fixture")
        redirected = urllib.request.HTTPRedirectHandler().redirect_request(
            request, io.BytesIO(), 302, "", HTTPMessage(), "https://example.test/")
        assert redirected is not None
        self.assertFalse(redirected.has_header("Authorization"))

    def test_missing_key_outside_macos(self):
        with patch.dict(os.environ, {"FAL_KEY": ""}), patch.object(sys, "platform", "linux"), \
                self.assertRaisesRegex(SystemExit, "FAL_KEY"):
            self.main()
        self.urlopen.assert_not_called()

    def test_invalid_responses_do_not_echo_the_server_body(self):
        self.urlopen.side_effect = urllib.error.HTTPError(
            "https://api.fal.ai", 403, "denied", HTTPMessage(), io.BytesIO(b"private"))
        with self.assertRaisesRegex(SystemExit, "HTTP 403") as error:
            self.main()
        self.assertNotIn("private", str(error.exception))
        self.urlopen.side_effect = None
        self.urlopen.return_value = io.BytesIO(b'{"credits":null}')
        with self.assertRaisesRegex(SystemExit, "invalid"):
            self.main()
