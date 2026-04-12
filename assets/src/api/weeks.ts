import type { Week } from "../types";

const BASE = "/api";

async function fetchJson<T>(url: string): Promise<T> {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${res.status} ${res.statusText}`);
  return res.json() as Promise<T>;
}

export async function fetchWeek(startDate: string): Promise<Week> {
  const data = await fetchJson<{ week: Week }>(`${BASE}/weeks/${startDate}`);
  return data.week;
}

export async function saveWeekQuote(
  startDate: string,
  text: string,
  author: string,
): Promise<void> {
  const res = await fetch(`${BASE}/weeks/${startDate}/quote`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ text, author }),
  });
  if (!res.ok) throw new Error(`${res.status}`);
}

export async function fetchWeekSlotTargets(
  startDate: string,
): Promise<Record<string, unknown>> {
  const data = await fetchJson<{ slot_targets: Record<string, unknown> }>(
    `${BASE}/weeks/${startDate}/slot-targets`,
  );
  return data.slot_targets;
}

export async function saveWeekSlotTargets(
  startDate: string,
  targets: Record<string, unknown>,
): Promise<void> {
  const res = await fetch(`${BASE}/weeks/${startDate}/slot-targets`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ slot_targets: targets }),
  });
  if (!res.ok) throw new Error(`${res.status}`);
}
