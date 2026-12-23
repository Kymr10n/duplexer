#!/bin/bash
# Local test for merge_once.sh. Needs qpdf, pdftotext and python3 on the host.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MERGE="$HERE/../docker/scripts/merge_once.sh"
RESOLVE="$HERE/../docker/scripts/resolve.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export INBOX="$WORK/inbox" OUTBOX="$WORK/outbox" LOGFILE="$WORK/duplexer.log"
export BACKUP_DIR="$WORK/backup" STATE_DIR="$WORK/state" SETTLE_SECONDS=0
export PENDING_DIR="$WORK/pending" REJECTED_DIR="$WORK/rejected"
mkdir -p "$INBOX" "$OUTBOX" "$STATE_DIR" "$PENDING_DIR" "$REJECTED_DIR"

pdf() { # pdf FILE LABEL...  Create a PDF in the inbox with one page per label.
  local file="$INBOX/$1"
  shift
  python3 "$HERE/make_pdf.py" "$file" "$@"
}
page_text() { pdftotext "$1" - | tr -d '\f' | grep -v '^$' | paste -sd,; }
inbox_count() { find "$INBOX" -name '*.pdf' | wc -l; }
outbox_count() { find "$OUTBOX" -name 'duplex_*.pdf' | wc -l; }
pending_count() { find "$PENDING_DIR" -name '*.pdf' | wc -l; }
rejected_count() { find "$REJECTED_DIR" -name '*.pdf' | wc -l; }
pending_token() { local f; f=$(find "$PENDING_DIR" -name '*.pdf' | head -n1); f=${f##*/}; echo "${f%%_*}"; }
reset() { # Empty every work directory, hidden files included, and the log.
  find "$INBOX" "$OUTBOX" "$STATE_DIR" "$PENDING_DIR" "$REJECTED_DIR" -mindepth 1 -delete
  : >"$LOGFILE"
}
hold() { # hold  Merge a 4 page pair with the approval gate on and a notifier that does nothing.
  pdf scan1.pdf "Page 1" "Page 3"
  sleep 0.01
  pdf scan2.pdf "Page 4" "Page 2"
  APPROVAL_EMAIL=me@example.org NOTIFY=true "$MERGE"
}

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

echo "# approval gate holds the merge"
hold
check "nothing delivered" 0 "$(outbox_count)"
check "one pending file" 1 "$(pending_count)"
check "inbox emptied" 0 "$(inbox_count)"
check "hold logged" 1 "$(grep -c 'held for approval' "$LOGFILE")"
token=$(pending_token)
check "token is 32 hex chars" yes "$([[ $token =~ ^[0-9a-f]{32}$ ]] && echo yes || echo no)"

echo "# approve delivers it under its plain name"
"$RESOLVE" approve "$token" test
check "delivered" 1 "$(outbox_count)"
check "pending empty" 0 "$(pending_count)"
check "plain name" yes "$([[ $(basename "$OUTBOX"/duplex_*.pdf) =~ ^duplex_[0-9]{8}_[0-9]{6}\.pdf$ ]] && echo yes || echo no)"
check "page order" "Page 1,Page 2,Page 3,Page 4" "$(page_text "$OUTBOX"/duplex_*.pdf)"
check "no temp file left" 0 "$(find "$OUTBOX" -name '.*' | wc -l)"
rc=0; "$RESOLVE" approve "$token" test >/dev/null || rc=$?
check "second approve reports unknown token" 2 "$rc"
rc=0; "$RESOLVE" approve not-a-token >/dev/null || rc=$?
check "malformed token refused" 1 "$rc"
reset

echo "# reject moves it aside"
hold
"$RESOLVE" reject "$(pending_token)" test
check "nothing delivered" 0 "$(outbox_count)"
check "rejected" 1 "$(rejected_count)"
check "pending empty" 0 "$(pending_count)"
reset

echo "# marker files on the share are honoured by the sweep"
hold
touch "$PENDING_DIR/APPROVE_$(pending_token)" "$PENDING_DIR/REJECT_0123456789abcdef0123456789abcdef"
"$RESOLVE" sweep
check "delivered" 1 "$(outbox_count)"
check "markers removed" 0 "$(find "$PENDING_DIR" -name '*_*' ! -name '*.pdf' | wc -l)"
reset

echo "# unanswered merges are delivered after the timeout"
hold
touch -d '-2 hours' "$PENDING_DIR"/*.pdf
APPROVAL_TIMEOUT_HOURS=3 "$RESOLVE" sweep
check "still pending before the timeout" 1 "$(pending_count)"
APPROVAL_TIMEOUT_HOURS=1 "$RESOLVE" sweep
check "delivered after the timeout" 1 "$(outbox_count)"
check "timeout logged" 1 "$(grep -c 'timeout' "$LOGFILE")"
reset
hold
touch -d '-2 days' "$PENDING_DIR"/*.pdf
APPROVAL_TIMEOUT_HOURS=0 "$RESOLVE" sweep
check "timeout 0 waits forever" 1 "$(pending_count)"
reset

echo "# the approval mail carries the links and the document"
pdf scan1.pdf "Page 1" "Page 3"; sleep 0.01; pdf scan2.pdf "Page 4" "Page 2"
mkdir -p "$WORK/mail"
APPROVAL_EMAIL=me@example.org SMTP_HOST=mail.example.org SMTP_USER=user SMTP_PASSWORD=secret \
  WEBHOOK_EXTERNAL_URL=https://duplexer.example.org/ NOTIFY_DRY_RUN="$WORK/mail" "$MERGE"
token=$(pending_token)
check "still pending" 1 "$(pending_count)"
check "mail written" 1 "$(find "$WORK/mail" -name "$token.eml" | wc -l)"
check "mail content" "me@example.org|1|$(stat -c %s "$PENDING_DIR"/*.pdf)|True|True|True" \
  "$(python3 "$HERE/read_mail.py" "$WORK/mail/$token.eml" "$token")"
reset

echo "# missing mail settings deliver directly"
pdf scan1.pdf "Page 1"; sleep 0.01; pdf scan2.pdf "Page 2"
APPROVAL_EMAIL=me@example.org "$MERGE"
check "delivered" 1 "$(outbox_count)"
check "reason logged" 1 "$(grep -c 'mail not configured' "$LOGFILE")"
reset

echo "# a failing notifier delivers directly"
pdf scan1.pdf "Page 1"; sleep 0.01; pdf scan2.pdf "Page 2"
APPROVAL_EMAIL=me@example.org NOTIFY=false "$MERGE"
check "delivered" 1 "$(outbox_count)"
check "pending empty" 0 "$(pending_count)"
check "error logged" 1 "$(grep -c 'approval mail failed' "$LOGFILE")"
reset

if ((fail)); then
  echo "FAILED"
  exit 1
fi
echo "ALL TESTS PASSED"
