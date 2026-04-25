#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# deploy-local-macos.sh
#
# NOT a generic production deploy script.
# This deploys by pulling from origin/main into the local Mac checkout at
# ~/web/sheetwork and restarting the launchd-managed Phoenix server.
#
# Prerequisites:
#   - The repo is checked out at ~/web/sheetwork
#   - ~/web/sheetwork/.env exists with production env vars
#   - The launchd agent com.bmiller.sheetwork is loaded
#     (see README.md § "Local macOS deployment" for first-time setup)
#
# Usage:
#   cd ~/web/sheetwork && ./scripts/deploy-local-macos.sh
# ─────────────────────────────────────────────────────────────────────────────

set -e

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$REPO_DIR/.env"
LAUNCHD_LABEL="com.bmiller.sheetwork"

echo "==> Loading environment"
if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: $ENV_FILE not found" >&2
  exit 1
fi
set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

cd "$REPO_DIR"

echo "==> Pulling latest from origin/main"
git pull origin main

echo "==> Fetching dependencies"
mix deps.get --only prod

echo "==> Compiling (Elixir + Rust NIF)"
mix compile

echo "==> Building React SPA"
(cd assets && npm run build)

echo "==> Building Phoenix assets"
mix assets.deploy

echo "==> Digesting static files"
mix phx.digest

echo "==> Running migrations"
mix ecto.migrate

echo "==> Restarting server via launchd"
launchctl kickstart -k "gui/$(id -u)/$LAUNCHD_LABEL"

echo "==> Done. Server restarting on port ${PORT:-4000}."
