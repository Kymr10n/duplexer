#!/bin/bash
# First-time setup: create .env from the template, create the NAS directories, validate.
set -euo pipefail
cd "$(dirname "$0")"

if [[ ! -f .env ]]; then
  cp .env.template .env
  echo "Created .env. Fill in NAS_HOST and DOCKER_CONTEXT, and check the paths."
  read -r -p "Open it in ${EDITOR:-nano} now? [y/N] " reply
  [[ $reply =~ ^[Yy]$ ]] && "${EDITOR:-nano}" .env
fi

# shellcheck source=scripts/lib.sh
source scripts/lib.sh
load_env NAS_HOST INBOX_PATH LOGS_PATH
# shellcheck disable=SC2029  # paths expand on this side on purpose
ssh "$NAS_HOST" "mkdir -p '$INBOX_PATH' '$LOGS_PATH'" || echo "could not create directories on $NAS_HOST"

scripts/validate-env.sh
echo
echo "Next: make build-remote up   (then: make logs)"
