#!/bin/bash
# Watch $INBOX and run merge_once.sh whenever something changes, or at least every
# INOTIFY_TIMEOUT seconds (inotify does not always fire on network mounts).
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

HEARTBEAT_INTERVAL="${HEARTBEAT_INTERVAL:-300}"
INOTIFY_TIMEOUT="${INOTIFY_TIMEOUT:-60}"
MERGE="$(dirname "$0")/merge_once.sh"
ROTATE="$(dirname "$0")/logrotate.sh"

mkdir -p "$(dirname "$LOGFILE")" "$INBOX"
log INFO "watcher started, monitoring $INBOX (heartbeat ${HEARTBEAT_INTERVAL}s, poll ${INOTIFY_TIMEOUT}s)"

last_heartbeat=0
while true; do
  inotifywait -q -t "$INOTIFY_TIMEOUT" -e close_write,moved_to,create "$INBOX" >/dev/null 2>&1 || true

  "$MERGE" || log WARN "merge_once.sh exited with code $? (continuing)"

  now=$(date +%s)
  if ((now - last_heartbeat >= HEARTBEAT_INTERVAL)); then
    log INFO "still alive"
    "$ROTATE" || true
    last_heartbeat=$now
  fi
done
