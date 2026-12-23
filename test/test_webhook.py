"""Tests for docker/scripts/webhook.py: GET never acts, POST runs resolve.sh with the token."""
import http.client
import os
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from urllib.parse import urlencode

HERE = Path(__file__).resolve().parent
WEBHOOK = HERE.parent / "docker" / "scripts" / "webhook.py"
KNOWN = "a" * 32
UNKNOWN = "b" * 32

STUB = """#!/bin/bash
# Records its arguments; exits 2 unless the token has a pending file, like resolve.sh.
echo "$*" >> "$RECORD"
ls "$PENDING_DIR/$2"_*.pdf >/dev/null 2>&1
"""


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class WebhookTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = Path(tempfile.mkdtemp())
        cls.pending = cls.work / "pending"
        cls.pending.mkdir()
        (cls.pending / f"{KNOWN}_duplex_20260101_120000.pdf").write_bytes(b"%PDF-1.4 stub")
        cls.record = cls.work / "calls"
        stub = cls.work / "resolve.sh"
        stub.write_text(STUB)
        stub.chmod(0o755)
        cls.port = free_port()
        env = dict(os.environ, WEBHOOK_PORT=str(cls.port), PENDING_DIR=str(cls.pending), RESOLVE=str(stub),
                   RECORD=str(cls.record), LOGFILE=str(cls.work / "log"))
        cls.proc = subprocess.Popen([sys.executable, str(WEBHOOK)], env=env, stdout=subprocess.DEVNULL)
        for _ in range(50):
            try:
                cls.request("GET", "/health")
                return
            except OSError:
                time.sleep(0.1)
        raise RuntimeError("webhook did not start")

    @classmethod
    def tearDownClass(cls):
        cls.proc.terminate()
        cls.proc.wait(timeout=5)

    @classmethod
    def request(cls, method, path, body=None):
        conn = http.client.HTTPConnection("127.0.0.1", cls.port, timeout=5)
        headers = {"Content-Type": "application/x-www-form-urlencoded"} if body else {}
        conn.request(method, path, body=body, headers=headers)
        resp = conn.getresponse()
        data = resp.read().decode()
        conn.close()
        return resp.status, data, resp.headers

    def calls(self):
        return self.record.read_text().splitlines() if self.record.exists() else []

    def setUp(self):
        if self.record.exists():
            self.record.unlink()

    def test_health(self):
        status, data, _ = self.request("GET", "/health")
        self.assertEqual(status, 200)
        self.assertIn('"ok"', data)

    def test_get_shows_confirmation_without_acting(self):
        status, data, headers = self.request("GET", f"/approve?token={KNOWN}")
        self.assertEqual(status, 200)
        self.assertIn('<form method="post" action="/approve"', data)
        self.assertIn("duplex_20260101_120000.pdf", data)
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertEqual(self.calls(), [])

    def test_head_does_nothing(self):
        status, data, _ = self.request("HEAD", f"/reject?token={KNOWN}")
        self.assertEqual(status, 200)
        self.assertEqual(data, "")
        self.assertEqual(self.calls(), [])

    def test_get_rejects_bad_and_unknown_tokens(self):
        self.assertEqual(self.request("GET", "/approve?token=nope")[0], 400)
        self.assertEqual(self.request("GET", "/approve")[0], 400)
        self.assertEqual(self.request("GET", f"/approve?token={UNKNOWN}")[0], 404)
        self.assertEqual(self.request("GET", "/status")[0], 404)
        self.assertEqual(self.calls(), [])

    def test_post_runs_resolve(self):
        status, data, _ = self.request("POST", "/approve", urlencode({"token": KNOWN}))
        self.assertEqual(status, 200)
        self.assertIn("<h1>Approved</h1>", data)
        self.assertIn("delivered to Paperless", data)
        self.assertEqual(self.calls(), [f"approve {KNOWN} email link"])

    def test_post_reject_runs_resolve(self):
        status, data, _ = self.request("POST", "/reject", urlencode({"token": KNOWN}))
        self.assertEqual(status, 200)
        self.assertIn("<h1>Rejected</h1>", data)
        self.assertEqual(self.calls(), [f"reject {KNOWN} email link"])

    def test_post_reject_unknown_token(self):
        status, _, _ = self.request("POST", "/reject", urlencode({"token": UNKNOWN}))
        self.assertEqual(status, 404)
        self.assertEqual(self.calls(), [f"reject {UNKNOWN} email link"])

    def test_post_bad_token_and_path(self):
        self.assertEqual(self.request("POST", "/approve", urlencode({"token": "x"}))[0], 400)
        self.assertEqual(self.request("POST", "/approve", "")[0], 400)
        self.assertEqual(self.request("POST", "/health", urlencode({"token": KNOWN}))[0], 404)
        self.assertEqual(self.calls(), [])


if __name__ == "__main__":
    unittest.main()
