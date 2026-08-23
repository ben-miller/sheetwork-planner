# offline-status-page

A Cloudflare Worker that sits in front of `sheetwork.app`. It's not part of
the Phoenix app and doesn't run on your laptop — it runs on Cloudflare's
edge, which is the point: it stays up even when your laptop (and the
`cloudflared` tunnel on it) are both off.

## Why this exists

sheetwork is hosted from a personal laptop via a Cloudflare Tunnel, not a
VPS — cheaper, but it means the laptop isn't guaranteed to be reachable.
Without this Worker, visitors hitting `sheetwork.app` while the laptop is
offline would see Cloudflare's generic tunnel error page (a 522/523).
Instead, they see a small page explaining it's a personal project, not a
production service, and to try again later.

## How it works

`src/index.js` tries the real origin first (the Tunnel-backed app). If that
fetch times out or comes back with a 502/503/522/523/524 (Tunnel-specific
"origin unreachable" statuses), it serves the offline page instead. When
the app is actually up, traffic passes straight through — this Worker is
invisible in the normal case.

## Staying visually in sync with the app

`src/theme.json` is **generated, not hand-written** — regenerated from the
app's own CSS every time you deploy, so the offline page's colors follow
whatever the app actually looks like instead of slowly drifting from a
one-off hardcoded palette:

- Light/dark daisyUI tokens come from `assets/css/app.css`
- The actual page background (the light blue) comes from `--sw-app-bg` in
  `assets/css/theme-default.css` — that's a separate custom token, not part
  of daisyUI's `base-100`/etc, since those only style component surfaces,
  not the page itself.

## Deploying

```
mix sheetwork.deploy_worker
```

Run from the repo root. This is a Mix task (`lib/mix/tasks/sheetwork/deploy_worker.ex`),
not a shell script, to match how the rest of this repo's one-off operational
commands work (see `mix sheetwork.prewarm`). It regenerates `theme.json` from
the current CSS, then runs `wrangler deploy`.

Requires `wrangler` on `PATH` and an authenticated session (`wrangler login`
once, interactively — can't be scripted).

## Requirements

- Free Cloudflare Workers plan (100K requests/day) — no hosting cost.
- The route (`sheetwork.app/*`) is configured in `wrangler.toml`, tied to
  the same Cloudflare account/zone as the existing Tunnel.
