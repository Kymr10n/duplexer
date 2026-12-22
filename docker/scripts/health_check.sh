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

for tool in qpdf inotifywait; do
  command -v "$tool" >/dev/null || {
    echo "$tool is missing"
    exit 1
  }
done

echo "OK"
