#!/usr/bin/env python3
"""Send the mail that asks for approval of a merged document.

    notify.py approval PDF TOKEN PAGES ODD_NAME EVEN_NAME

Settings come from the environment: SMTP_HOST, SMTP_PORT (465 uses TLS from the start, anything
else STARTTLS), SMTP_USER, the password from SMTP_PASSWORD_FILE (default /run/secrets/smtp_password)
or SMTP_PASSWORD, SMTP_FROM (default SMTP_USER), APPROVAL_EMAIL, WEBHOOK_EXTERNAL_URL,
APPROVAL_TIMEOUT_HOURS and APPROVAL_ATTACH_MAX_MB. With NOTIFY_DRY_RUN=DIR the message is written
to DIR/TOKEN.eml instead of being sent. Exits 1 with the reason logged when the mail cannot go out.
"""
import html
import smtplib
import ssl
import sys
from email.message import EmailMessage
from pathlib import Path

from common import TOKEN_RE, env, log

REQUIRED = ("SMTP_HOST", "SMTP_USER", "APPROVAL_EMAIL", "WEBHOOK_EXTERNAL_URL")


def password():
    path = env("SMTP_PASSWORD_FILE", "/run/secrets/smtp_password")
    try:
        return Path(path).read_text(encoding="utf-8").strip()
    except OSError:
        return env("SMTP_PASSWORD")


def approval_message(pdf, token, pages, odd, even):
    name = pdf.name.removeprefix(token + "_")
    base = env("WEBHOOK_EXTERNAL_URL").rstrip("/")
    approve = f"{base}/approve?token={token}"
    reject = f"{base}/reject?token={token}"
    hours = int(env("APPROVAL_TIMEOUT_HOURS", "24"))
    if hours > 0:
        waiting = f"If you do nothing, it is delivered to Paperless after {hours} hours."
    else:
        waiting = "It waits until you decide."
    manual = (f"Without internet access: create an empty file named APPROVE_{token} or "
              f"REJECT_{token} in the pending folder next to the document.")

    text = f"""Duplexer merged two scans into one document of {pages} pages.

Odd pages:  {odd}
Even pages: {even}
Result:     {name}

Approve, deliver to Paperless:
{approve}

Reject, keep it out of Paperless:
{reject}

{waiting}
{manual}
"""
    e = html.escape
    body = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Duplexer: approve {e(name)}</title></head>
<body style="font-family:system-ui,sans-serif;max-width:36rem;margin:2rem auto;line-height:1.5">
<p>Duplexer merged two scans into one document of {pages} pages.</p>
<table style="border-collapse:collapse">
<tr><td style="padding:.1rem 1rem .1rem 0">Odd pages</td><td>{e(odd)}</td></tr>
<tr><td style="padding:.1rem 1rem .1rem 0">Even pages</td><td>{e(even)}</td></tr>
<tr><td style="padding:.1rem 1rem .1rem 0">Result</td><td>{e(name)}</td></tr>
</table>
<p style="margin:2rem 0">
<a href="{e(approve)}" style="background:#2e7d32;color:#fff;padding:.8rem 1.4rem;border-radius:.4rem;text-decoration:none;margin-right:1rem">Approve</a>
<a href="{e(reject)}" style="background:#c62828;color:#fff;padding:.8rem 1.4rem;border-radius:.4rem;text-decoration:none">Reject</a>
</p>
<p>Each link opens a page with one confirmation button, so nothing happens by just opening it.</p>
<p>{e(waiting)}</p>
<p style="color:#555;font-size:.9rem">{e(manual)}</p>
</body></html>
"""
    msg = EmailMessage()
    msg["Subject"] = f"Duplexer: approve {name} ({pages} pages)"
    msg["From"] = env("SMTP_FROM", env("SMTP_USER"))
    msg["To"] = env("APPROVAL_EMAIL")
    msg.set_content(text)
    msg.add_alternative(body, subtype="html")

    limit = int(env("APPROVAL_ATTACH_MAX_MB", "15")) * 1024 * 1024
    size = pdf.stat().st_size
    if size <= limit:
        msg.add_attachment(pdf.read_bytes(), maintype="application", subtype="pdf", filename=name)
    else:
        msg.get_body(("plain",)).set_content(
            text + f"\nThe document ({size // 1024 // 1024} MB) is too large to attach; find it in the pending folder.\n")
    return msg


def send(msg):
    host, port = env("SMTP_HOST"), int(env("SMTP_PORT", "587"))
    context = ssl.create_default_context()
    if port == 465:
        server = smtplib.SMTP_SSL(host, port, timeout=30, context=context)
    else:
        server = smtplib.SMTP(host, port, timeout=30)
        server.starttls(context=context)
    with server:
        server.login(env("SMTP_USER"), password())
        server.send_message(msg)


def main(argv):
    if len(argv) != 7 or argv[1] != "approval":
        print(__doc__, file=sys.stderr)
        return 1
    _, _, pdf, token, pages, odd, even = argv
    if not TOKEN_RE.match(token):
        log("ERROR", f"notify: invalid token {token}")
        return 1
    missing = [name for name in REQUIRED if not env(name)]
    if not password():
        missing.append("SMTP_PASSWORD_FILE")
    if missing:
        log("ERROR", f"mail not configured: {', '.join(missing)} missing")
        return 1
    try:
        msg = approval_message(Path(pdf), token, int(pages), odd, even)
        if env("NOTIFY_DRY_RUN"):
            out = Path(env("NOTIFY_DRY_RUN")) / f"{token}.eml"
            out.write_bytes(msg.as_bytes())
            log("INFO", f"approval mail written to {out} (dry run)")
        else:
            send(msg)
            log("INFO", f"approval mail sent to {msg['To']} for {Path(pdf).name}")
    except Exception as exc:  # one line in the log is what the operator needs
        log("ERROR", f"approval mail failed: {type(exc).__name__}: {exc}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
