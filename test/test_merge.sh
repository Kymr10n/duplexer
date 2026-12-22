#!/bin/bash
# Local test for merge_once.sh. Needs qpdf, pdftotext and python3 on the host.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MERGE="$HERE/../docker/scripts/merge_once.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export INBOX="$WORK/inbox" OUTBOX="$WORK/outbox" LOGFILE="$WORK/duplexer.log"
export BACKUP_DIR="$WORK/backup" STATE_DIR="$WORK/state" SETTLE_SECONDS=0
mkdir -p "$INBOX" "$OUTBOX" "$STATE_DIR"

pdf() { # pdf FILE LABEL...  Create a PDF in the inbox with one page per label.
  local file="$INBOX/$1"
  shift
  python3 "$HERE/make_pdf.py" "$file" "$@"
}
page_text() { pdftotext "$1" - | tr -d '\f' | grep -v '^$' | paste -sd,; }
inbox_count() { find "$INBOX" -name '*.pdf' | wc -l; }
outbox_count() { find "$OUTBOX" -name 'duplex_*.pdf' | wc -l; }
reset() { rm -f "$INBOX"/* "$OUTBOX"/* "$STATE_DIR"/*; }

fail=0
check() { # check DESCRIPTION EXPECTED ACTUAL
  if [[ "$2" == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected '$2', got '$3'"
    fail=1
  fi
}

echo "# merges an 8 page pair, even pages reversed"
pdf scan1.pdf "Page 1" "Page 3" "Page 5" "Page 7"
sleep 0.01 # make scan2 the newer file
pdf scan2.pdf "Page 8" "Page 6" "Page 4" "Page 2"
"$MERGE"
check "one output file" 1 "$(outbox_count)"
check "page order" "Page 1,Page 2,Page 3,Page 4,Page 5,Page 6,Page 7,Page 8" "$(page_text "$OUTBOX"/duplex_*.pdf)"
check "inbox emptied" 0 "$(inbox_count)"
check "backups kept" 2 "$(find "$BACKUP_DIR" -name '*.pdf' | wc -l)"
check "no temp file left" 0 "$(find "$OUTBOX" -name '.*' | wc -l)"
reset

echo "# odd total page count, filename hint overrides age"
pdf b_even.pdf "Page 4" "Page 2"
sleep 0.01
pdf a_odd.pdf "Page 1" "Page 3" "Page 5"
"$MERGE"
check "page order" "Page 1,Page 2,Page 3,Page 4,Page 5" "$(page_text "$OUTBOX"/duplex_*.pdf)"
reset

echo "# EVEN_REVERSED=false keeps the even order"
pdf scan1.pdf "Page 1" "Page 3"
sleep 0.01
pdf scan2.pdf "Page 2" "Page 4"
EVEN_REVERSED=false "$MERGE"
check "page order" "Page 1,Page 2,Page 3,Page 4" "$(page_text "$OUTBOX"/duplex_*.pdf)"
reset

echo "# single file waits"
pdf scan1.pdf "Page 1"
"$MERGE"
check "nothing merged" 0 "$(outbox_count)"
check "file kept" 1 "$(inbox_count)"
"$MERGE"
check "waiting is logged once" 1 "$(grep -c 'waiting for its partner' "$LOGFILE")"
reset

echo "# three files are refused"
pdf a.pdf "Page 1"; pdf b.pdf "Page 2"; pdf c.pdf "Page 3"
"$MERGE"
check "nothing merged" 0 "$(outbox_count)"
check "files kept" 3 "$(inbox_count)"
check "warning logged" 1 "$(grep -c 'expected 2' "$LOGFILE")"
reset

echo "# page counts that cannot be a duplex pair are refused"
pdf scan1.pdf "Page 1" "Page 3" "Page 5"
sleep 0.01
pdf scan2.pdf "Page 8" "Page 6" "Page 4" "Page 2"
"$MERGE"
check "nothing merged" 0 "$(outbox_count)"
check "files kept" 2 "$(inbox_count)"
check "error logged" 1 "$(grep -c 'not a duplex pair' "$LOGFILE")"
reset

echo "# a non-PDF is reported and left in place"
pdf scan1.pdf "Page 1"
echo "hello" >"$INBOX/scan2.pdf"
"$MERGE"
check "nothing merged" 0 "$(outbox_count)"
check "files kept" 2 "$(inbox_count)"
check "error logged" 1 "$(grep -c 'not a PDF' "$LOGFILE")"
reset

echo "# hidden files are ignored"
pdf scan1.pdf "Page 1"
pdf ._scan1.pdf "junk"
"$MERGE"
check "nothing merged" 0 "$(outbox_count)"
reset

echo "# BACKUP_KEEP_DAYS=0 disables backups"
pdf scan1.pdf "Page 1"; sleep 0.01; pdf scan2.pdf "Page 2"
rm -rf "$BACKUP_DIR"
BACKUP_KEEP_DAYS=0 "$MERGE"
check "merged" 1 "$(outbox_count)"
check "no backup dir" no "$([[ -d $BACKUP_DIR ]] && echo yes || echo no)"
reset

if ((fail)); then
  echo "FAILED"
  exit 1
fi
echo "ALL TESTS PASSED"
