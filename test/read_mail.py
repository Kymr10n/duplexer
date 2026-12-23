#!/usr/bin/env python3
"""Summarise an approval mail for test_merge.sh: to|pdf parts|pdf bytes|approve link|reject link|clean name.

    read_mail.py FILE.eml TOKEN
"""
import email
import sys
from email import policy

with open(sys.argv[1], "rb") as f:
    msg = email.message_from_binary_file(f, policy=policy.default)
token = sys.argv[2]
pdfs = [p for p in msg.walk() if p.get_content_type() == "application/pdf"]
plain = msg.get_body(("plain",)).get_content()
rich = msg.get_body(("html",)).get_content()
print(msg["To"], len(pdfs), len(pdfs[0].get_payload(decode=True)) if pdfs else 0,
      f"https://duplexer.example.org/approve?token={token}" in plain,
      f"https://duplexer.example.org/reject?token={token}" in rich,
      token not in (pdfs[0].get_filename() if pdfs else ""), sep="|")
