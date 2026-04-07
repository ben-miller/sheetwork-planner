# Local Worktree DNS Setup

Each git worktree gets its own URL: `http://<branch>.sheetwork`

For example:
- `http://main.sheetwork` → main worktree
- `http://feature-foo.sheetwork` → feature-foo worktree

No port numbers. Branch switches automatically via worktrunk hooks.

---

## How it works

```
http://feature-foo.sheetwork
        │
        ▼ dnsmasq
*.sheetwork → 127.0.0.1
        │
        ▼ nginx :80
Rewrites Host: feature-foo.sheetwork → feature-foo.localhost
Proxies to localhost:4000
        │
        ▼ portree proxy :4000
Routes by subdomain (feature-foo) → Phoenix on :41XX
        │
        ▼
Phoenix server in feature-foo worktree
```

**Why the host rewrite?** portree's proxy only accepts `<branch>.localhost` in the Host header. nginx bridges the gap by rewriting `<branch>.sheetwork` → `<branch>.localhost` before forwarding.

**Port assignment:** portree deterministically hashes the branch name into a port in the 4100–4199 range. Same branch always gets the same port.

**Lifecycle:** worktrunk hooks run `portree up` when a worktree is created and `portree down` before it's removed. The proxy and nginx config are static — no changes needed when worktrees come and go.

---

## Prerequisites

Install via Homebrew:

```bash
brew install dnsmasq nginx portree worktrunk
```

---

## Setup (one-time per machine)

### 1. dnsmasq — wildcard DNS

Add to `/opt/homebrew/etc/dnsmasq.conf`:

```
address=/.sheetwork/127.0.0.1
```

Tell macOS to use dnsmasq for `.sheetwork` queries:

```bash
sudo sh -c 'echo "nameserver 127.0.0.1" > /etc/resolver/sheetwork'
```

Start dnsmasq (needs root to bind port 53):

```bash
sudo brew services start dnsmasq
```

Verify:

```bash
dscacheutil -q host -a name main.sheetwork
# Expected: ip_address: 127.0.0.1
```

### 2. nginx — port 80 reverse proxy

Copy the config file from the repo:

```bash
cp /path/to/sheetwork/docs/nginx/sheetwork.conf /opt/homebrew/etc/nginx/servers/sheetwork.conf
```

The file is at `docs/nginx/sheetwork.conf` in the repo. Start nginx as root (required to bind port 80):

```bash
sudo brew services start nginx
```

Verify:

```bash
sudo lsof -i :80 -sTCP:LISTEN
# Expected: nginx process listening
```

### 3. portree proxy — persistent daemon

The LaunchAgent plist is at `docs/launchagents/dev.portree.proxy.plist` in the repo.
Copy it and load it:

```bash
cp /path/to/sheetwork/docs/launchagents/dev.portree.proxy.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/dev.portree.proxy.plist
```

The plist runs `portree proxy start` from the sheetwork repo directory on login, keeping it alive automatically.

Verify portree is running:

```bash
pgrep -la portree
```

Verify it routes correctly — after `portree up` in a worktree:

```bash
curl -H "Host: main.localhost" http://localhost:4000
# Expected: HTML response from Phoenix
```

### 4. Flush DNS cache

After all the above:

```bash
sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder
```

---

## In-repo config (already versioned)

These files are checked into the repo and need no manual setup:

| File | Purpose |
|------|---------|
| `.portree.toml` | portree service config — `mix phx.server`, port range 4100–4199, proxy on 4000 |
| `.config/wt.toml` | worktrunk hooks — `portree up` on create, `portree down` on remove |

---

## Daily workflow

Worktree routing is fully automatic once the one-time setup is done.

```bash
# Create a new worktree — portree up runs automatically
wt switch --create my-feature

# http://my-feature.sheetwork is immediately available (once Phoenix starts)

# Remove a worktree — portree down runs automatically
wt remove
```

Check what's running across all worktrees:

```bash
portree ls
```

---

## Troubleshooting

### "Firefox can't connect to the server"

Work through the stack top-down:

**1. DNS resolving?**
```bash
dscacheutil -q host -a name main.sheetwork
```
If no result: check dnsmasq is running (`pgrep dnsmasq`) and `/etc/resolver/sheetwork` exists.

**2. nginx on port 80?**
```bash
sudo lsof -i :80 -sTCP:LISTEN
```
If missing: `sudo brew services start nginx`. Check config with `sudo nginx -t`.

**3. portree proxy running?**
```bash
pgrep -la portree
```
If missing: `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/dev.portree.proxy.plist`
or manually: `portree proxy start`

**4. Phoenix running in the worktree?**
```bash
portree ls
```
If the worktree shows as stopped: `portree up`

**5. Port 4000 already in use?**
```bash
lsof -i :4000 -sTCP:LISTEN
```
If something other than portree is there (e.g. a stale Phoenix process): `kill <pid>`

### "portree: missing subdomain in Host header"

portree only accepts `<branch>.localhost` in the Host header. This means nginx isn't rewriting the Host header correctly. Check that `/opt/homebrew/etc/nginx/servers/sheetwork.conf` contains `proxy_set_header Host $branch.localhost` and that nginx was reloaded after the change (`sudo nginx -s reload`).

### Browser searches instead of navigating

Prefix the URL with `http://`: `http://main.sheetwork`. Browsers don't recognize `.sheetwork` as a real TLD so they send bare hostnames to the search engine.

### After a machine restart

dnsmasq and nginx should restart automatically (they're brew services running as root).
The portree proxy LaunchAgent (`dev.portree.proxy.plist`) starts at login.
You'll still need to run `portree up` in each worktree you want active, or use `wt switch` to trigger the hook.
