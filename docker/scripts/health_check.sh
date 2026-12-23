#!/bin/bash
# Container health check: watcher running, directories writable, log recent, tools present.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

MAX_LOG_AGE="${MAX_LOG_AGE:-3600}" # seconds; the watcher heartbeats every 5 minutes

pgrep -f watch.sh >/dev/null || {
  echo "watch.sh is not running"
  exit 1
}

for dir in "$INBOX" "$OUTBOX" "$(dirname "$LOGFILE")"; do
  [[ -d "$dir" && -w "$dir" ]] || {
    echo "not a writable directory: $dir"
    exit 1
  }
done

if [[ -f "$LOGFILE" ]]; then
  age=$(($(date +%s) - $(stat -c %Y "$LOGFILE")))
  ((age <= MAX_LOG_AGE)) || {
    echo "log not updated for ${age}s"
    exit 1
  }
fi

for tool in qpdf inotifywait python3; do
  command -v "$tool" >/dev/null || {
    echo "$tool is missing"
    exit 1
  }
done

if approval_enabled; then
  python3 -c 'import sys, urllib.request; sys.exit(urllib.request.urlopen(sys.argv[1], timeout=5).status != 200)' \
    "http://127.0.0.1:${WEBHOOK_PORT:-8083}/health" 2>/dev/null || {
    echo "webhook server does not answer"
    exit 1
  }
fi

echo "OK"
