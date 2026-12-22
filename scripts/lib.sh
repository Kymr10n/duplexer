#!/bin/bash
# Shared helper for the host-side scripts. Source it, do not run it.

# load_env VAR...  Source the repo's .env and fail if any VAR is still empty.
load_env() {
  local root
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # shellcheck disable=SC1091
  [[ -f "$root/.env" ]] && source "$root/.env"
  local v missing=()
  for v in "$@"; do
    [[ -n "${!v:-}" ]] || missing+=("$v")
  done
  if ((${#missing[@]})); then
    echo "Not set in $root/.env: ${missing[*]}. Copy .env.template to .env and fill it in." >&2
    exit 1
  fi
}
