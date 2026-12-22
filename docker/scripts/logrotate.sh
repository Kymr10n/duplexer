#!/bin/bash
# Rotate $LOGFILE once it exceeds LOG_MAX_SIZE bytes, keeping LOG_MAX_FILES old copies.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

LOG_MAX_SIZE="${LOG_MAX_SIZE:-104857600}" # 100 MB
LOG_MAX_FILES="${LOG_MAX_FILES:-5}"

[[ -f "$LOGFILE" ]] || exit 0
size=$(stat -c %s "$LOGFILE")
((size >= LOG_MAX_SIZE)) || exit 0

rm -f "$LOGFILE.$LOG_MAX_FILES"
for ((i = LOG_MAX_FILES - 1; i >= 1; i--)); do
  [[ -f "$LOGFILE.$i" ]] && mv "$LOGFILE.$i" "$LOGFILE.$((i + 1))"
done
mv "$LOGFILE" "$LOGFILE.1"
log INFO "log rotated, previous file was $size bytes"
