"""Shared bits of the duplexer Python scripts: logging in the lib.sh format, env lookup, tokens."""
import os
import re
import time

TOKEN_RE = re.compile(r"^[0-9a-f]{32}$")


def env(name, default=None):
    """Environment variable NAME, or DEFAULT when unset or empty."""
    return os.environ.get(name) or default


def log(level, msg):
    """Write "[date time] [LEVEL] msg" to stdout and to $LOGFILE, like log() in lib.sh."""
    line = f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] [{level}] {msg}"
    print(line, flush=True)
    try:
        with open(env("LOGFILE", "/logs/duplexer.log"), "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except OSError:
        pass
