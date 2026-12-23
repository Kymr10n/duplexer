#!/usr/bin/env python3
"""Answer the links in the approval mail.

    GET  /approve?token=T   page naming the pending document with one confirmation button
    GET  /reject?token=T    same, for rejecting
    POST /approve, /reject  form field token=T: runs resolve.sh and reports the result
    GET  /health            {"status": "ok"}

Opening a link changes nothing: mail scanners and link previews fetch GET pages, so only the POST
acts. Listens on 0.0.0.0:WEBHOOK_PORT (8083). RESOLVE and PENDING_DIR can be overridden for tests.
"""
import glob
import html
import json
import os
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

from common import TOKEN_RE, env, log

HERE = os.path.dirname(os.path.abspath(__file__))
RESOLVE = env("RESOLVE", os.path.join(HERE, "resolve.sh"))
PENDING_DIR = env("PENDING_DIR", "/logs/pending")
PORT = int(env("WEBHOOK_PORT", "8083"))
ACTIONS = {"/approve": "approve", "/reject": "reject"}
COLORS = {"approve": "#2e7d32", "reject": "#c62828"}
DONE = {"approve": "Approved", "reject": "Rejected"}

PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Duplexer</title>
<style>body{{font-family:system-ui,sans-serif;max-width:32rem;margin:3rem auto;padding:0 1rem;line-height:1.5}}
button{{font-size:1.1rem;padding:.7rem 1.4rem;border:0;border-radius:.4rem;color:#fff;background:{color};cursor:pointer}}</style>
</head><body><h1>{title}</h1><p>{body}</p>{form}</body></html>
"""


def pending_name(token):
    """Plain file name of the pending document for TOKEN, or None."""
    hits = glob.glob(os.path.join(PENDING_DIR, f"{token}_*.pdf"))
    return os.path.basename(hits[0]).removeprefix(token + "_") if hits else None


class Handler(BaseHTTPRequestHandler):
    server_version = "duplexer"
    sys_version = ""

    def log_message(self, fmt, *args):  # health checks every 30 s would flood the log
        pass

    def page(self, status, title, body, form="", color="#555"):
        data = PAGE.format(title=html.escape(title), body=html.escape(body), form=form, color=color).encode()
        self.reply(status, data, "text/html; charset=utf-8")

    def reply(self, status, data, ctype):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def token_from(self, query):
        token = parse_qs(query).get("token", [""])[0]
        return token if TOKEN_RE.match(token) else None

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/health":
            return self.reply(200, json.dumps({"status": "ok"}).encode(), "application/json")
        action = ACTIONS.get(url.path)
        if action is None:
            return self.page(404, "Not found", "")
        token = self.token_from(url.query)
        if token is None:
            return self.page(400, "Invalid link", "The link is incomplete or damaged.")
        name = pending_name(token)
        if name is None:
            return self.page(404, "Nothing to do", "This document was already approved or rejected, or the link is unknown.")
        form = (f'<form method="post" action="{url.path}"><input type="hidden" name="token" value="{token}">'
                f'<button type="submit">{action.title()} {html.escape(name)}</button></form>')
        self.page(200, f"{action.title()} this document?", f"{name}: nothing happens until you press the button.",
                  form, COLORS[action])

    def do_POST(self):
        action = ACTIONS.get(urlparse(self.path).path)
        if action is None:
            return self.page(404, "Not found", "")
        length = min(int(self.headers.get("Content-Length") or 0), 4096)
        token = self.token_from(self.rfile.read(length).decode(errors="replace"))
        if token is None:
            return self.page(400, "Invalid request", "No valid token was sent.")
        result = subprocess.run([RESOLVE, action, token, "email link"], capture_output=True, text=True, timeout=120)
        if result.returncode == 0:
            done = "delivered to Paperless" if action == "approve" else "kept out of Paperless, see the rejected folder"
            return self.page(200, DONE[action], f"The document was {done}.", color=COLORS[action])
        if result.returncode == 2:
            return self.page(404, "Nothing to do", "This document was already approved or rejected.")
        log("ERROR", f"webhook: resolve.sh {action} failed ({result.returncode}): {result.stderr.strip()}")
        self.page(500, "Something went wrong", "The action failed, see the duplexer log.")


def main():
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    log("INFO", f"webhook listening on port {PORT}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
