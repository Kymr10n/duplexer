#!/bin/bash
# Shared defaults and logging for the duplexer scripts. Source it, do not run it.

INBOX="${INBOX:-/duplex-inbox}"
OUTBOX="${OUTBOX:-/paperless-consume}"
LOGFILE="${LOGFILE:-/logs/duplexer.log}"
BACKUP_DIR="${BACKUP_DIR:-/logs/backup}"
STATE_DIR="${STATE_DIR:-${TMPDIR:-/tmp}}"

# Approval by mail: set APPROVAL_EMAIL to hold every merge in PENDING_DIR until it is approved.
APPROVAL_EMAIL="${APPROVAL_EMAIL:-}"
APPROVAL_TIMEOUT_HOURS="${APPROVAL_TIMEOUT_HOURS:-24}" # unanswered merges are delivered after this, 0 waits forever
PENDING_DIR="${PENDING_DIR:-/logs/pending}"
REJECTED_DIR="${REJECTED_DIR:-/logs/rejected}"

approval_enabled() { [[ -n "$APPROVAL_EMAIL" ]]; }

# Tokens name a pending merge in links, marker files and file names: 32 hex characters.
new_token() { python3 -c 'import secrets; print(secrets.token_hex(16))'; }
valid_token() { [[ "$1" =~ ^[0-9a-f]{32}$ ]]; }

# log LEVEL MESSAGE...  Writes "[date time] [LEVEL] message" to stdout and to $LOGFILE.
log() {
  local level="$1"
  shift
  local msg
  msg="[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $*"
  echo "$msg"
  echo "$msg" >>"$LOGFILE" 2>/dev/null || true
}

# log_once KEY LEVEL MESSAGE...  Like log, but silent while the message for KEY is unchanged.
# Use it for conditions that persist across watcher passes, so they are reported once.
log_once() {
  local key="$1"
  shift
  local state="$STATE_DIR/duplexer.$key"
  [[ -f "$state" && "$(<"$state")" == "$*" ]] && return 0
  printf '%s' "$*" >"$state"
  log "$@"
}

# log_reset KEY  Forget the last log_once message for KEY.
log_reset() {
  rm -f "$STATE_DIR/duplexer.$1"
}
