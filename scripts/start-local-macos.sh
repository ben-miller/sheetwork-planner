#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# start-local-macos.sh
#
# NOT a generic production startup script.
# This is a macOS-specific helper that sources a local .env file and starts
# the Phoenix server via `mix phx.server`. It is intended to be called by
# a launchd agent (com.bmiller.sheetwork) on the local Mac that serves as
# the production host. See README.md § "Local macOS deployment" for setup.
# ─────────────────────────────────────────────────────────────────────────────

set -e

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$REPO_DIR/.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: $ENV_FILE not found" >&2
  exit 1
fi

# Export all vars from .env into the environment.
set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

cd "$REPO_DIR"
exec mix phx.server
