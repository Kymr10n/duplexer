#!/bin/bash
# Live view of the deployed container: status, health, inbox and recent log, refreshed every 30 s.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
load_env NAS_HOST DOCKER_CONTEXT INBOX_PATH LOGS_PATH
cd "$(dirname "$0")/.."

while true; do
  clear
  echo "Duplexer monitor  $(date)   target: $NAS_HOST   (Ctrl+C to exit)"
  echo
  echo "== container"
  make -s status health || true
  echo
  echo "== inbox $INBOX_PATH"
  # shellcheck disable=SC2029  # paths expand on this side on purpose
  ssh "$NAS_HOST" "ls -la '$INBOX_PATH'" || echo "cannot access inbox"
  echo
  echo "== log"
  # shellcheck disable=SC2029  # paths expand on this side on purpose
  ssh "$NAS_HOST" "tail -5 '$LOGS_PATH/duplexer.log'" || echo "no log yet"
  sleep 30
done
