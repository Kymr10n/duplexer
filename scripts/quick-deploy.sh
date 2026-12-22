#!/bin/bash
# Build on the NAS, start the container and report its health.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
load_env NAS_HOST DOCKER_CONTEXT
cd "$(dirname "$0")/.."

echo "Deploying to $NAS_HOST (docker context $DOCKER_CONTEXT)"
make build-remote up
sleep 10
make health || echo "health check failed, see: make logs"
make status
