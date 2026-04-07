# Plan: Per-worktree DNS routing (Option B)

**Goal:** Each git worktree gets a URL `http://<branch>.sheetwork:4000` automatically.

## Stack

```
http://feature0.sheetwork:4000
       ↓
dnsmasq: *.sheetwork → 127.0.0.1  (one-time wildcard)
       ↓ port 4000
portree proxy (routes by Host header subdomain → per-worktree port)
       ↓
Phoenix in feature0 worktree on port 41XX (managed by portree)
```

## Components

### One-time setup (done once, stays forever)

1. **dnsmasq** — `/opt/homebrew/etc/dnsmasq.conf`: `address=/.sheetwork/127.0.0.1`
2. **macOS resolver** — `/etc/resolver/sheetwork`: `nameserver 127.0.0.1`
3. **portree proxy daemon** — `~/Library/LaunchAgents/dev.portree.proxy.plist`

### Per-repo config (in this repo)

4. **worktrunk hooks** — `.config/wt.toml`:
   - `post-start`: `portree up` (starts Phoenix in newly created worktree)
   - `pre-remove`: `portree down` (stops Phoenix before worktree is deleted)

## Port note

portree proxy runs on port 4000 (`proxy_port` in `.portree.toml`).
URLs are therefore `http://branch.sheetwork:4000`.
Port 80 redirect can be added later via pfctl if desired.

## Unknown to verify

portree proxy docs show `.localhost` in examples but routes by Host header subdomain.
It should be TLD-agnostic — verify with a quick test after setup.
If it rejects non-.localhost domains, add Caddy as a thin front-end proxy on port 80.
