#!/bin/bash
# Prepare the local development environment: test directories and a dev image.
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p test-inbox test-outbox test-logs
docker compose -f docker-compose.dev.yml build duplexer

cat <<MSG
Development environment ready.

  make dev-up                 start the container (and an optional Paperless stack)
  cp odd.pdf even.pdf test-inbox/
  make dev-logs               follow the container log
  make test                   run shellcheck and the merge test
MSG
