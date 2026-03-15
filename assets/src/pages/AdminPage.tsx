import { useState, useCallback, useRef, useEffect } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { fetchWeeks, createWeek } from '../api/weeks'
import { fetchDefaultDayTags, saveDefaultDayTags, fetchAllTags, fetchDefaultQuote, saveDefaultQuote, fetchSlotRegistry, saveSlotRegistry, fetchDefaultSlotTargets, saveDefaultSlotTargets } from '../api/config'
import { TagPicker } from '../components/TagPicker'
import WeekLayout from '../components/WeekLayout'

const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

function nextMonday(): string {
  const d = new Date()
  const day = d.getDay()
  const daysUntilMonday = day === 0 ? 1 : 8 - day
  d.setDate(d.getDate() + daysUntilMonday)
  return d.toISOString().slice(0, 10)
}

// ── Slot Registry Editor ──────────────────────────────────────────────────────

type RegistryRow = { key: string; label: string; offers: string }

function registryFromData(data: Record<string, unknown>): RegistryRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>
    const offers = (c.offers as string[] | undefined) ?? []
    return { key, label: String(c.label ?? ''), offers: offers.join(' ') }
  })
}

function registryToData(rows: RegistryRow[]): Record<string, unknown> {
  return Object.fromEntries(rows.map(r => {
    const offers = r.offers.trim().split(/\s+/).filter(Boolean)
    return [r.key, { tags: [], label: r.label, scope: 'day', ...(offers.length ? { offers } : {}) }]
  }))
}

function SlotRegistryEditor({ data, onSave }: { data: Record<string, unknown>; onSave: (d: Record<string, unknown>) => void }) {
  const [rows, setRows] = useState<RegistryRow[]>(() => registryFromData(data))
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => { setRows(registryFromData(data)) }, [data])

  const save = (next: RegistryRow[]) => {
    setRows(next)
    if (timer.current) clearTimeout(timer.current)
    timer.current = setTimeout(() => onSave(registryToData(next)), 500)
  }

  const update = (i: number, patch: Partial<RegistryRow>) =>
    save(rows.map((r, j) => j === i ? { ...r, ...patch } : r))

  const remove = (i: number) => save(rows.filter((_, j) => j !== i))

  const add = () => save([...rows, { key: '', label: '', offers: '' }])

  return (
    <div>
      <div className="grid gap-1" style={{ gridTemplateColumns: '10rem 1fr 1fr auto' }}>
        <span className="text-xs font-medium text-base-content/40 pb-1">Key</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Label</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Offers (space-separated)</span>
        <span />
        {rows.map((r, i) => (
          <>
            <input key={`k${i}`} value={r.key} onChange={e => update(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`l${i}`} value={r.label} onChange={e => update(i, { label: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`o${i}`} value={r.offers} onChange={e => update(i, { offers: e.target.value })}
              placeholder="e.g. in-shibuya morning"
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <button key={`d${i}`} onClick={() => remove(i)}
              className="text-base-content/30 hover:text-error text-lg leading-none px-1">×</button>
          </>
        ))}
      </div>
      <button onClick={add} className="mt-2 text-xs text-base-content/40 hover:text-base-content">+ Add slot</button>
    </div>
  )
}

// ── Default Slot Targets Editor ───────────────────────────────────────────────

type TargetRow = { key: string; label: string; tags: string; target: string; important: boolean }

function targetsFromData(data: Record<string, unknown>): TargetRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>
    const tags = (c.tags as string[] | undefined) ?? []
    const target = c.target != null ? String(c.target) : ''
    return { key, label: String(c.label ?? ''), tags: tags.join(' '), target, important: Boolean(c.important) }
  })
}

function targetsToData(rows: TargetRow[]): Record<string, unknown> {
  return Object.fromEntries(rows.map(r => {
    const tags = r.tags.trim().split(/\s+/).filter(Boolean)
    const targetStr = r.target.trim()
    const targetNum = Number(targetStr)
    const target = targetStr === '' ? undefined : (!isNaN(targetNum) && String(targetNum) === targetStr ? targetNum : targetStr)
    const entry: Record<string, unknown> = { tags, label: r.label, scope: 'week' }
    if (target !== undefined) entry.target = target
    if (r.important) entry.important = true
    return [r.key, entry]
  }))
}

function SlotTargetsEditor({ data, onSave }: { data: Record<string, unknown>; onSave: (d: Record<string, unknown>) => void }) {
  const [rows, setRows] = useState<TargetRow[]>(() => targetsFromData(data))
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => { setRows(targetsFromData(data)) }, [data])

  const save = (next: TargetRow[]) => {
    setRows(next)
    if (timer.current) clearTimeout(timer.current)
    timer.current = setTimeout(() => onSave(targetsToData(next)), 500)
  }

  const update = (i: number, patch: Partial<TargetRow>) =>
    save(rows.map((r, j) => j === i ? { ...r, ...patch } : r))

  const remove = (i: number) => save(rows.filter((_, j) => j !== i))

  const add = () => save([...rows, { key: '', label: '', tags: '', target: '', important: false }])

  return (
    <div>
      <div className="grid gap-1 items-center" style={{ gridTemplateColumns: '9rem 1fr 9rem 4rem auto auto' }}>
        <span className="text-xs font-medium text-base-content/40 pb-1">Key</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Label</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Tags</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Target</span>
        <span className="text-xs font-medium text-base-content/40 pb-1 text-center">Imp.</span>
        <span />
        {rows.map((r, i) => (
          <>
            <input key={`k${i}`} value={r.key} onChange={e => update(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`l${i}`} value={r.label} onChange={e => update(i, { label: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`t${i}`} value={r.tags} onChange={e => update(i, { tags: e.target.value })}
              placeholder="e.g. chores"
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`tg${i}`} value={r.target} onChange={e => update(i, { target: e.target.value })}
              placeholder=""
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <div key={`imp${i}`} className="flex justify-center">
              <input type="checkbox" checked={r.important} onChange={e => update(i, { important: e.target.checked })}
                className="checkbox checkbox-xs" />
            </div>
            <button key={`d${i}`} onClick={() => remove(i)}
              className="text-base-content/30 hover:text-error text-lg leading-none px-1">×</button>
          </>
        ))}
      </div>
      <button onClick={add} className="mt-2 text-xs text-base-content/40 hover:text-base-content">+ Add slot type</button>
    </div>
  )
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function AdminPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const qc = useQueryClient()
  const { data: weeks } = useQuery({ queryKey: ['weeks'], queryFn: fetchWeeks })
  const { data: defaultTags, isLoading: tagsLoading } = useQuery({ queryKey: ['default-day-tags'], queryFn: fetchDefaultDayTags })
  const { data: defaultQuote } = useQuery({ queryKey: ['default-quote'], queryFn: fetchDefaultQuote })
  const { data: slotRegistry } = useQuery({ queryKey: ['slot-registry'], queryFn: fetchSlotRegistry })
  const { data: defaultSlotTargets } = useQuery({ queryKey: ['default-slot-targets'], queryFn: fetchDefaultSlotTargets })
  const [quoteText, setQuoteText] = useState('')
  const [quoteAuthor, setQuoteAuthor] = useState('')
  const quoteTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => {
    setQuoteText(defaultQuote?.text ?? '')
    setQuoteAuthor(defaultQuote?.author ?? '')
  }, [defaultQuote?.text, defaultQuote?.author])

  const saveQuote = (text: string, author: string) => {
    if (quoteTimer.current) clearTimeout(quoteTimer.current)
    quoteTimer.current = setTimeout(() => saveDefaultQuote(text, author), 600)
  }

  const { data: allTags = [] } = useQuery({ queryKey: ['tags'], queryFn: fetchAllTags })
  const sorted = [...(weeks ?? [])].sort((a, b) => b.start_date.localeCompare(a.start_date))
  const [newDate, setNewDate] = useState(nextMonday)
  const weekExists = (weeks ?? []).some(w => w.start_date === newDate)
  const [creating, setCreating] = useState(false)
  const [createError, setCreateError] = useState<string | null>(null)
  const saveTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  const handleCreate = async () => {
    setCreating(true)
    setCreateError(null)
    try {
      await createWeek(newDate)
      await qc.invalidateQueries({ queryKey: ['weeks'] })
      setNewDate(nextMonday())
    } catch (e: unknown) {
      setCreateError(e instanceof Error ? e.message : 'Failed')
    } finally {
      setCreating(false)
    }
  }

  const handleTagChange = useCallback((dow: number, tags: string[]) => {
    const updated = { ...(defaultTags ?? {}), [String(dow)]: tags }
    if (saveTimer.current) clearTimeout(saveTimer.current)
    saveTimer.current = setTimeout(() => saveDefaultDayTags(updated), 500)
    qc.setQueryData(['default-day-tags'], updated)
  }, [defaultTags, qc])

  return (
    <WeekLayout>
      <div className="h-full overflow-y-auto p-8 max-w-3xl mx-auto w-full">

        {/* ── Weeks ─────────────────────────────────────────────────── */}
        <section className="mb-10">
          <h2 className="font-libertinus-sans text-lg font-semibold mb-4">Weeks</h2>
          <div className="flex items-center gap-3 mb-4">
            <input
              type="date"
              value={newDate}
              onChange={e => setNewDate(e.target.value)}
              className="border border-base-300 rounded-lg px-2 py-1 text-sm bg-base-100"
            />
            <button
              onClick={handleCreate}
              disabled={creating || weekExists}
              className="px-3 py-1.5 rounded-lg bg-base-content text-base-100 text-sm font-libertinus-sans font-medium disabled:opacity-50"
            >
              {creating ? 'Creating…' : 'Create Week'}
            </button>
            {weekExists && <span className="text-base-content/40 text-sm">already exists</span>}
            {!weekExists && createError && <span className="text-error text-sm">{createError}</span>}
          </div>
          <div className="flex flex-col gap-1">
            {sorted.map(w => (
              <div key={w.start_date} className={`flex items-center justify-between px-3 py-2 rounded-lg border ${w.start_date === startDate ? 'border-base-content/40 bg-base-200' : 'border-base-300 bg-base-100'}`}>
                <span className="text-sm font-libertinus-sans">{w.start_date} – {w.end_date}</span>
                <Link to={`/week/${w.start_date}/planner`} className="text-sm text-base-content/50 hover:text-base-content">
                  Open →
                </Link>
              </div>
            ))}
          </div>
        </section>

        {/* ── Default Quote ─────────────────────────────────────────── */}
        <section className="mb-10">
          <h2 className="font-libertinus-sans text-lg font-semibold mb-4">Default Quote</h2>
          <div className="flex flex-col gap-2">
            <textarea
              value={quoteText}
              onChange={e => { setQuoteText(e.target.value); saveQuote(e.target.value, quoteAuthor) }}
              placeholder="Quote text…"
              rows={3}
              className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus bg-base-100 resize-none outline-none focus:border-base-content/40"
            />
            <input
              value={quoteAuthor}
              onChange={e => { setQuoteAuthor(e.target.value); saveQuote(quoteText, e.target.value) }}
              placeholder="Author…"
              className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus-sans bg-base-100 outline-none focus:border-base-content/40"
            />
          </div>
        </section>

        {/* ── Slot Registry ─────────────────────────────────────────── */}
        <section className="mb-10">
          <h2 className="font-libertinus-sans text-lg font-semibold mb-1">Slot Registry</h2>
          <p className="text-xs text-base-content/50 mb-3">Day insertion slots — universal across all weeks. Offers = tags injected when the slot is active.</p>
          {slotRegistry && <SlotRegistryEditor data={slotRegistry} onSave={saveSlotRegistry} />}
        </section>

        {/* ── Default Slot Targets ───────────────────────────────────── */}
        <section className="mb-10">
          <h2 className="font-libertinus-sans text-lg font-semibold mb-1">Default Slot Targets</h2>
          <p className="text-xs text-base-content/50 mb-3">Week slot definitions — default for all weeks. Override per week via YAML <code className="font-mono">slot_targets:</code>.</p>
          {defaultSlotTargets && <SlotTargetsEditor data={defaultSlotTargets} onSave={saveDefaultSlotTargets} />}
        </section>

        {/* ── Default Day Tags ──────────────────────────────────────── */}
        <section>
          <h2 className="font-libertinus-sans text-lg font-semibold mb-4">Default Day Tags</h2>
          {tagsLoading ? (
            <div className="text-sm text-base-content/40">Loading…</div>
          ) : (
            <div className="flex flex-col gap-4">
              {DAY_NAMES.map((name, i) => {
                const dow = i + 1
                const values = defaultTags?.[String(dow)] ?? []
                return (
                  <div key={dow} className="flex items-start gap-4">
                    <span className="text-sm font-libertinus-sans w-20 pt-1 text-base-content/60">{name}</span>
                    <TagPicker label="" values={values} options={allTags} onChange={tags => handleTagChange(dow, tags)} />
                  </div>
                )
              })}
            </div>
          )}
        </section>

      </div>
    </WeekLayout>
  )
}
