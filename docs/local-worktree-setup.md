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

**Lifecycle:** worktrunk hooks run `portree down` before a worktree is removed. The proxy and nginx config are static — no changes needed when worktrees come and go.

---

## Prerequisites

Install via Homebrew:

```bash
brew install dnsmasq nginx portree worktrunk jq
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

### 4. `phx` fish function

Add to your fish functions (or copy from the snippet below into `~/.config/fish/functions/phx.fish`):

```fish
function phx
    set port (portree ls --json | jq -r --arg w (git branch --show-current) '.[] | select(.worktree == $w) | .port')
    if test -z "$port"
        echo "phx: no portree entry for current branch"
        return 1
    end
    PORT=$port mix do compile, phx.server
end
```

This replaces `mix phx.server` — it looks up the portree-assigned port for the current branch and starts Phoenix on it, with logs in your terminal and Ctrl+C to kill.

### 5. Flush DNS cache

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
| `.config/wt.toml` | worktrunk hooks — `portree down` before worktree removal |

---

## Daily workflow

```bash
# Start Phoenix in the current worktree (logs visible, Ctrl+C to kill)
phx

# Create a new worktree, switch to it, start Phoenix
wt switch --create my-feature
phx

# http://my-feature.sheetwork is available once Phoenix starts

# Remove a worktree — portree down runs automatically before deletion
wt remove
```

Check port assignments and running status across all worktrees:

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
If the worktree shows as stopped: `phx`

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
Run `phx` in each worktree you want active.
