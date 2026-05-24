#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# tunnel.sh
#
# Starts the Cloudflare Tunnel that exposes sheetwork.app → localhost:4000.
# Requires cloudflared to be installed (brew install cloudflared) and the
# tunnel credentials to exist at ~/.cloudflared/.
#
# Run this in a persistent terminal session alongside the Phoenix server.
# The tunnel name and config live in ~/.cloudflared/config.yml.
# ─────────────────────────────────────────────────────────────────────────────

set -e

CLOUDFLARED="$(command -v cloudflared || echo /opt/homebrew/bin/cloudflared)"

if [ ! -x "$CLOUDFLARED" ]; then
  echo "ERROR: cloudflared not found. Install with: brew install cloudflared" >&2
  exit 1
fi

exec "$CLOUDFLARED" tunnel run sheetwork
