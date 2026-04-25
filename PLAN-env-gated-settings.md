# Plan: Environment-gated Settings section

## Goal

Hide the entire "Settings" section in the AdminPage when running in production.
In dev the section appears as today. In prod it is gone entirely.

## Steps

### 1. Expose env via `/api/app-settings` (backend)

In `ConfigController.show_app_settings`, add `"env" => Mix.env() |> to_string()`
to the response map alongside the existing app settings keys.

File: `lib/sheetwork_web/controllers/api/config_controller.ex`

### 2. Read env in the frontend

`appSettings["env"]` is already available wherever `fetchAppSettings` is used
(React Query, keyed `["app-settings"]`). Derive:

```ts
const isDev = appSettings["env"] === "dev";
```

### 3. Gate the Settings section in AdminPage

Wrap the entire `<section>` block (title "Settings" + all its checkboxes/selects)
in `{isDev && ...}`. No other columns (Defaults, Slot Tracks, Structure) are affected.

File: `assets/src/pages/AdminPage.tsx`

## Scope

- Hidden in prod, fully visible in dev
- No grayed-out/disabled state — hidden is cleaner
- All-or-nothing for the section; no per-setting granularity
- Other AdminPage columns unaffected
