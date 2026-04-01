const BASE = "/api";

type DefaultDayTags = Record<string, string[]>; // keys are "1"–"7"

export async function fetchAllTags(): Promise<string[]> {
  const res = await fetch(`${BASE}/tags`);
  if (!res.ok) throw new Error(`${res.status}`);
  const data = (await res.json()) as { tags: string[] };
  return data.tags;
}

export async function fetchDayTags(): Promise<string[]> {
  const res = await fetch(`${BASE}/day-tags`);
  if (!res.ok) throw new Error(`${res.status}`);
  const data = (await res.json()) as { day_tags: string[] };
  return data.day_tags;
}

export async function fetchDefaultDayTags(): Promise<DefaultDayTags> {
  const res = await fetch(`${BASE}/default-day-tags`);
  if (!res.ok) throw new Error(`${res.status}`);
  const data = (await res.json()) as { default_day_tags: DefaultDayTags };
  return data.default_day_tags;
}

export async function fetchDefaultQuote(): Promise<{
  text: string;
  author: string | null;
}> {
  const res = await fetch(`${BASE}/default-quote`);
  if (!res.ok) throw new Error(`${res.status}`);
  const data = (await res.json()) as {
    default_quote: { text: string; author: string | null };
  };
  return data.default_quote;
}

export async function saveDefaultQuote(
  text: string,
  author: string,
): Promise<void> {
  const res = await fetch(`${BASE}/default-quote`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ text, author }),
  });
  if (!res.ok) throw new Error(`${res.status}`);
}

export async function saveDefaultDayTags(tags: DefaultDayTags): Promise<void> {
  const res = await fetch(`${BASE}/default-day-tags`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ default_day_tags: tags }),
  });
  if (!res.ok) throw new Error(`${res.status}`);
}

export async function fetchSlotTracks(): Promise<Record<string, unknown>> {
  const res = await fetch(`${BASE}/slot-registry`);
  if (!res.ok) throw new Error(`${res.status}`);
  const data = (await res.json()) as { slot_registry: Record<string, unknown> };
  return data.slot_registry;
}

export async function deleteSlotTrack(name: string): Promise<void> {
  const res = await fetch(`${BASE}/slot-registry/${encodeURIComponent(name)}`, {
    method: "DELETE",
  });
  if (!res.ok) throw new Error(`${res.status}`);
}

export async function saveSlotTracks(
  tracks: Record<string, unknown>,
): Promise<void> {
  const res = await fetch(`${BASE}/slot-registry`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ slot_registry: tracks }),
  });
  if (!res.ok) throw new Error(`${res.status}`);
}

export async function fetchDefaultSlotTargets(): Promise<
  Record<string, unknown>
> {
  const res = await fetch(`${BASE}/default-slot-targets`);
  if (!res.ok) throw new Error(`${res.status}`);
  const data = (await res.json()) as {
    default_slot_targets: Record<string, unknown>;
  };
  return data.default_slot_targets;
}

export async function saveDefaultSlotTargets(
  targets: Record<string, unknown>,
): Promise<void> {
  const res = await fetch(`${BASE}/default-slot-targets`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ default_slot_targets: targets }),
  });
  if (!res.ok) throw new Error(`${res.status}`);
}

export async function fetchAppSettings(): Promise<Record<string, string>> {
  const res = await fetch(`${BASE}/app-settings`);
  if (!res.ok) throw new Error(`${res.status}`);
  const data = (await res.json()) as { app_settings: Record<string, string> };
  return data.app_settings;
}

export async function saveAppSettings(
  settings: Record<string, string>,
): Promise<void> {
  const res = await fetch(`${BASE}/app-settings`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ app_settings: settings }),
  });
  if (!res.ok) throw new Error(`${res.status}`);
}
