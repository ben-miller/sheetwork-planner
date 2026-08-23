// Sits in front of sheetwork.app. Tries the real origin (the Cloudflare
// Tunnel back to the laptop); if it's unreachable or slow, serves a static
// "offline" page instead of Cloudflare's generic 522/523 error.
//
// theme.json is generated from the app's own daisyUI theme (assets/css/app.css)
// by `mix sheetwork.deploy_worker` — don't hand-edit its colors here.

import theme from "./theme.json";

const TIMEOUT_MS = 4000;

function offlineHtml() {
  const css = (t) => `--sw-base-content: ${t["base-content"]};`;

  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>sheetwork - offline</title>
<style>
  :root { ${css(theme.light)} }
  @media (prefers-color-scheme: dark) {
    :root { ${css(theme.dark)} }
  }
  html {
    /* Matches the real app's page background exactly — it isn't part of
       daisyUI's light/dark split, so it stays the same in both here too. */
    background: ${theme.app_bg};
  }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    max-width: 32rem; margin: 4rem auto; padding: 0 1.5rem;
    text-align: center; line-height: 1.5;
    color: var(--sw-base-content);
  }
  h1 { font-size: 1.5rem; font-weight: 600; margin-bottom: 0.5rem; }
  p { opacity: 0.7; }
</style>
</head>
<body>
  <h1>sheetwork is offline</h1>
  <p>
    This is a personal project hosted from my laptop, not a server that's
    always on. It looks like my laptop is disconnected right now: try
    again later.
  </p>
</body>
</html>`;
}

function offlineResponse() {
  return new Response(offlineHtml(), {
    status: 503,
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store",
    },
  });
}

export default {
  async fetch(request) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), TIMEOUT_MS);

    try {
      const response = await fetch(request, { signal: controller.signal });
      clearTimeout(timeout);

      // Tunnel-specific "origin unreachable" statuses — treat as offline too.
      if ([502, 503, 522, 523, 524].includes(response.status)) {
        return offlineResponse();
      }
      return response;
    } catch {
      clearTimeout(timeout);
      return offlineResponse();
    }
  },
};
