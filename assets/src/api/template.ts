const BASE = "/api";

async function extractError(res: Response): Promise<string> {
  const text = await res.text();
  try {
    const data = JSON.parse(text) as { error?: string };
    return data.error ?? `${res.status}`;
  } catch {
    return `${res.status} ${res.statusText}`;
  }
}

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

export type TemplateData = {
  routines: RoutineRow[];
  core_task: RoutineRow | null;
  structure_yaml: string;
};

export async function fetchTemplate(): Promise<TemplateData> {
  return fetchJson<TemplateData>(`${BASE}/template`);
}

export async function updateStructure(yaml: string): Promise<TemplateData> {
  const res = await fetch(`${BASE}/template`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ yaml }),
  });
  if (!res.ok) throw new Error(await extractError(res));
  return res.json() as Promise<TemplateData>;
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
  if (!res.ok) throw new Error(await extractError(res));
  return res.json() as Promise<RoutineRow>;
}

export async function deleteRoutine(id: number): Promise<void> {
  const res = await fetch(`${BASE}/template/routines/${id}`, {
    method: "DELETE",
  });
  if (!res.ok) throw new Error(await extractError(res));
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
