#!/bin/bash
# Check the .env settings against the NAS: SSH access, Docker context, directories.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
load_env NAS_HOST DOCKER_CONTEXT INBOX_PATH CONSUME_PATH LOGS_PATH

fail=0
check() { # check DESCRIPTION COMMAND...
  if "${@:2}" >/dev/null 2>&1; then
    echo "ok    $1"
  else
    echo "FAIL  $1"
    fail=1
  fi
}

check "ssh $NAS_HOST" ssh -o ConnectTimeout=5 -o BatchMode=yes "$NAS_HOST" true
check "docker context $DOCKER_CONTEXT" docker --context "$DOCKER_CONTEXT" info
for d in "$INBOX_PATH" "$CONSUME_PATH" "$LOGS_PATH"; do
  check "directory $d on NAS" ssh "$NAS_HOST" "test -d '$d'"
done

if [[ -n "${APPROVAL_EMAIL:-}" ]]; then
  load_env SMTP_HOST SMTP_USER SMTP_PASSWORD_FILE WEBHOOK_EXTERNAL_URL
  check "password file $SMTP_PASSWORD_FILE on NAS" ssh "$NAS_HOST" "test -s '$SMTP_PASSWORD_FILE'"
  check "proxy network ${PROXY_NETWORK:-npm_default}" docker --context "$DOCKER_CONTEXT" network inspect "${PROXY_NETWORK:-npm_default}"
fi

((fail == 0)) && echo "Ready: make build-remote up"
exit $fail
