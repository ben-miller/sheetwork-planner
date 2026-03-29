const BASE = "/api";

export type RoutineItem = {
  text: string | null;
  kind: string;
  slot_name?: string;
  important?: boolean;
  only_tags?: string[];
  except_tags?: string[];
  children?: RoutineItem[];
};

export type RoutineRow = {
  id: number;
  name: string;
  kind: string;
  only_tags: string[];
  except_tags: string[];
  yaml: string;
  items: RoutineItem[];
};

async function fetchJson<T>(url: string): Promise<T> {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${res.status} ${res.statusText}`);
  return res.json() as Promise<T>;
}

export async function fetchTemplate(): Promise<{
  routines: RoutineRow[];
  core_task: RoutineRow | null;
}> {
  return fetchJson<{ routines: RoutineRow[]; core_task: RoutineRow | null }>(
    `${BASE}/template`,
  );
}

export async function updateRoutine(
  id: number,
  yaml: string,
): Promise<RoutineRow> {
  const res = await fetch(`${BASE}/template/routines/${id}`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ yaml }),
  });
  if (!res.ok) {
    const data = (await res.json()) as { error?: string };
    throw new Error(data.error ?? `${res.status}`);
  }
  return res.json() as Promise<RoutineRow>;
}

export async function deleteRoutine(id: number): Promise<void> {
  const res = await fetch(`${BASE}/template/routines/${id}`, {
    method: "DELETE",
  });
  if (!res.ok) {
    const data = (await res.json()) as { error?: string };
    throw new Error(data.error ?? `${res.status}`);
  }
}

export async function createRoutine(name: string): Promise<RoutineRow> {
  const res = await fetch(`${BASE}/template/routines`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ name }),
  });
  if (!res.ok) {
    const data = (await res.json()) as { error?: string };
    throw new Error(data.error ?? `${res.status}`);
  }
  return res.json() as Promise<RoutineRow>;
}

export async function repositionRoutine(
  id: number,
  position: number,
): Promise<void> {
  const res = await fetch(`${BASE}/template/routines/${id}/position`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ position }),
  });
  if (!res.ok) {
    const data = (await res.json()) as { error?: string };
    throw new Error(data.error ?? `${res.status}`);
  }
}

export async function fetchTemplateSnapshots(
  dates: string[],
): Promise<Record<string, RoutineRow[]>> {
  if (dates.length === 0) return {};
  const params = dates.map((d) => `dates[]=${encodeURIComponent(d)}`).join("&");
  return fetchJson<Record<string, RoutineRow[]>>(
    `${BASE}/template/snapshots?${params}`,
  );
}
