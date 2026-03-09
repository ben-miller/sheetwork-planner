const BASE = '/api'

type DefaultDayTags = Record<string, string[]>  // keys are "1"–"7"

export async function fetchAllTags(): Promise<string[]> {
  const res = await fetch(`${BASE}/tags`)
  if (!res.ok) throw new Error(`${res.status}`)
  const data = await res.json() as { tags: string[] }
  return data.tags
}

export async function fetchDefaultDayTags(): Promise<DefaultDayTags> {
  const res = await fetch(`${BASE}/default-day-tags`)
  if (!res.ok) throw new Error(`${res.status}`)
  const data = await res.json() as { default_day_tags: DefaultDayTags }
  return data.default_day_tags
}

export async function saveDefaultDayTags(tags: DefaultDayTags): Promise<void> {
  const res = await fetch(`${BASE}/default-day-tags`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ default_day_tags: tags }),
  })
  if (!res.ok) throw new Error(`${res.status}`)
}
