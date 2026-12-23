#!/bin/bash
# Resolve a merge that is held for approval in $PENDING_DIR.
#   resolve.sh approve TOKEN [REASON]   deliver it to $OUTBOX
#   resolve.sh reject  TOKEN [REASON]   move it to $REJECTED_DIR
#   resolve.sh sweep                    act on APPROVE_TOKEN / REJECT_TOKEN marker files and on
#                                       merges older than APPROVAL_TIMEOUT_HOURS (delivered)
# Exit 2 when TOKEN has no pending document: unknown, or already handled.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

mkdir -p "$PENDING_DIR"
exec 9>"$STATE_DIR/duplexer-resolve.lock"
flock 9

pending_of() { # pending_of TOKEN  Print the pending PDF of TOKEN, if any.
  find "$PENDING_DIR" -maxdepth 1 -type f -name "${1}_*.pdf" | head -n 1
}

resolve() { # resolve approve|reject TOKEN REASON
  local action="$1" token="$2" reason="$3" pending name
  valid_token "$token" || {
    log WARN "invalid token: $token"
    return 1
  }
  pending=$(pending_of "$token")
  [[ -n "$pending" ]] || {
    log INFO "no pending document for token $token (unknown or already handled)"
    return 2
  }
  name=${pending##*/}
  name=${name#"${token}_"}
  case "$action" in
    approve)
      cp "$pending" "$OUTBOX/.$name.tmp" # other filesystem: copy, then atomic mv
      mv "$OUTBOX/.$name.tmp" "$OUTBOX/$name"
      rm -f "$pending"
      log INFO "approved ($reason): $OUTBOX/$name"
      ;;
    reject)
      mkdir -p "$REJECTED_DIR"
      mv "$pending" "$REJECTED_DIR/$name"
      log WARN "rejected ($reason): $REJECTED_DIR/$name"
      ;;
    *)
      log ERROR "unknown action: $action"
      return 1
      ;;
  esac
}

sweep() {
  local marker base token pending
  for marker in "$PENDING_DIR"/APPROVE_* "$PENDING_DIR"/REJECT_*; do
    [[ -e "$marker" ]] || continue
    base=${marker##*/}
    token=${base#*_}
    case "$base" in
      APPROVE_*) resolve approve "$token" "marker file" || true ;;
      REJECT_*) resolve reject "$token" "marker file" || true ;;
    esac
    rm -f "$marker"
  done
  ((APPROVAL_TIMEOUT_HOURS > 0)) || return 0
  while IFS= read -r pending; do
    base=${pending##*/}
    token=${base%%_*}
    resolve approve "$token" "no answer within ${APPROVAL_TIMEOUT_HOURS}h, timeout" || true
  done < <(find "$PENDING_DIR" -maxdepth 1 -type f -name '*_*.pdf' -mmin +"$((APPROVAL_TIMEOUT_HOURS * 60))")
}

case "${1:-}" in
  approve | reject)
    [[ $# -ge 2 ]] || {
      echo "usage: $0 $1 TOKEN [REASON]" >&2
      exit 1
    }
    resolve "$1" "$2" "${3:-manual}"
    ;;
  sweep) sweep ;;
  *)
    echo "usage: $0 approve|reject TOKEN [REASON] | sweep" >&2
    exit 1
    ;;
esac
