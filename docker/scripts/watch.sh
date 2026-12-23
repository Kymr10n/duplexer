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
RESOLVE="$(dirname "$0")/resolve.sh"
WEBHOOK="$(dirname "$0")/webhook.py"

mkdir -p "$(dirname "$LOGFILE")" "$INBOX"
if approval_enabled; then
  mkdir -p "$PENDING_DIR" "$REJECTED_DIR"
  "$WEBHOOK" &
  WEBHOOK_PID=$!
  trap 'kill "$WEBHOOK_PID" 2>/dev/null' EXIT
  gate="approval by mail to $APPROVAL_EMAIL, timeout ${APPROVAL_TIMEOUT_HOURS}h"
else
  gate="direct delivery"
fi
log INFO "watcher started, monitoring $INBOX ($gate, heartbeat ${HEARTBEAT_INTERVAL}s, poll ${INOTIFY_TIMEOUT}s)"

last_heartbeat=0
while true; do
  inotifywait -q -t "$INOTIFY_TIMEOUT" -e close_write,moved_to,create "$INBOX" >/dev/null 2>&1 || true

  "$MERGE" || log WARN "merge_once.sh exited with code $? (continuing)"
  if approval_enabled; then
    "$RESOLVE" sweep || log WARN "resolve.sh sweep exited with code $? (continuing)"
    kill -0 "$WEBHOOK_PID" 2>/dev/null ||
      log_once webhook ERROR "webhook server is not running, the health check will restart the container"
  fi

  now=$(date +%s)
  if ((now - last_heartbeat >= HEARTBEAT_INTERVAL)); then
    log INFO "still alive"
    "$ROTATE" || true
    last_heartbeat=$now
  fi
done
