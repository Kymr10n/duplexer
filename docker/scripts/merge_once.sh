#!/bin/bash
# Merge one pair of odd/even PDF scans from $INBOX into a single duplex PDF in $OUTBOX.
# Safe to run repeatedly: exits 0 when there is nothing to do. The inbox is only ever
# emptied by a successful merge; anything it cannot handle is left in place and reported.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

BACKUP_KEEP_DAYS="${BACKUP_KEEP_DAYS:-30}" # days to keep copies of the originals, 0 disables
EVEN_REVERSED="${EVEN_REVERSED:-true}"     # even stack was scanned last page first
SETTLE_SECONDS="${SETTLE_SECONDS:-3}"      # wait to detect files that are still being written
NOTIFY="${NOTIFY:-$(dirname "$0")/notify.py}" # sends the approval mail, see lib.sh
RESOLVE="$(dirname "$0")/resolve.sh"

# One merge at a time: the watcher and a manual `docker exec` may overlap.
exec 9>"$STATE_DIR/duplexer-merge.lock"
flock -n 9 || exit 0

# PDFs in the inbox, oldest first. Hidden files (macOS "._x.pdf" over SMB) are ignored.
find_pdfs() {
  find "$INBOX" -maxdepth 1 -type f -iname '*.pdf' ! -name '.*' -printf '%T@ %p\n' |
    sort -n | cut -d' ' -f2-
}

validate_pdf() {
  local f="$1"
  file -b "$f" | grep -q '^PDF' || {
    log_once inbox ERROR "not a PDF, please remove it: $f"
    return 1
  }
  qpdf --check --warning-exit-0 "$f" >/dev/null 2>&1 || {
    log_once inbox ERROR "damaged or encrypted PDF, please remove it: $f"
    return 1
  }
}

mapfile -t FILES < <(find_pdfs)
COUNT=${#FILES[@]}

if ((COUNT == 0)); then
  log_reset inbox
  exit 0
fi
if ((COUNT == 1)); then
  log_once inbox INFO "one PDF in inbox, waiting for its partner: ${FILES[0]}"
  exit 0
fi
if ((COUNT > 2)); then
  log_once inbox WARN "$COUNT PDFs in inbox, expected 2. Remove the extra files: ${FILES[*]}"
  exit 0
fi

# Skip this pass if a file is still being copied in.
sizes_before=$(stat -c %s "${FILES[@]}" 2>/dev/null || true)
sleep "$SETTLE_SECONDS"
sizes_after=$(stat -c %s "${FILES[@]}" 2>/dev/null || true)
if [[ "$sizes_before" != "$sizes_after" ]]; then
  log INFO "a file is still being written, retrying later"
  exit 0
fi

# Older file was scanned first, so it holds the odd pages, unless the names say otherwise.
ODD="${FILES[0]}"
EVEN="${FILES[1]}"
if [[ "${ODD,,}" == *even* || "${EVEN,,}" == *odd* ]]; then
  ODD="${FILES[1]}"
  EVEN="${FILES[0]}"
fi

validate_pdf "$ODD" || exit 0
validate_pdf "$EVEN" || exit 0

n_odd=$(qpdf --show-npages "$ODD")
n_even=$(qpdf --show-npages "$EVEN")
if ((n_odd != n_even && n_odd != n_even + 1)); then
  log_once inbox ERROR "not a duplex pair: odd file has $n_odd pages, even file has $n_even." \
    "Odd needs the same count or one more. Name the files *odd*.pdf and *even*.pdf if they were misassigned."
  exit 0
fi

TS=$(date +%Y%m%d_%H%M%S)
OUT="$OUTBOX/duplex_$TS.pdf"
TMP_OUT="$OUTBOX/.duplex_$TS.pdf.tmp" # same filesystem as OUT, so the final mv is atomic
trap 'rm -f "$TMP_OUT"' EXIT

needed=$(($(stat -c %s "$ODD") + $(stat -c %s "$EVEN")))
available=$(df --output=avail -B1 "$OUTBOX" | tail -1)
if ((available < needed)); then
  log ERROR "not enough space in $OUTBOX: $available bytes free, $needed needed"
  exit 1
fi

log INFO "merging odd=$ODD ($n_odd pages) even=$EVEN ($n_even pages) -> $OUT"

if ((BACKUP_KEEP_DAYS > 0)); then
  mkdir -p "$BACKUP_DIR"
  cp "$ODD" "$BACKUP_DIR/${TS}_odd_$(basename "$ODD")"
  cp "$EVEN" "$BACKUP_DIR/${TS}_even_$(basename "$EVEN")"
  find "$BACKUP_DIR" -maxdepth 1 -name '*.pdf' -mtime +"$BACKUP_KEEP_DAYS" -delete
fi

even_range=1-z
[[ "$EVEN_REVERSED" == true ]] && even_range=z-1
qpdf --collate --empty --pages "$ODD" 1-z "$EVEN" "$even_range" -- "$TMP_OUT"
qpdf --check --warning-exit-0 "$TMP_OUT" >/dev/null

DEST="$OUT"
if approval_enabled; then
  # Hold the result in PENDING_DIR until someone approves it; resolve.sh moves it on.
  token=$(new_token)
  mkdir -p "$PENDING_DIR"
  DEST="$PENDING_DIR/${token}_$(basename "$OUT")"
fi
mv "$TMP_OUT" "$DEST"
rm -f "$ODD" "$EVEN"
log_reset inbox

if ! approval_enabled; then
  log INFO "done: $OUT ($((n_odd + n_even)) pages)"
  exit 0
fi
log INFO "held for approval: $DEST ($((n_odd + n_even)) pages)"
if "$NOTIFY" approval "$DEST" "$token" "$((n_odd + n_even))" "$(basename "$ODD")" "$(basename "$EVEN")"; then
  log_reset mail
else
  log_once mail ERROR "approval mail failed, delivering without approval until mail works again"
  "$RESOLVE" approve "$token" "mail failed"
fi
