import { useState, useRef, useEffect } from 'react'
import { useParams, useNavigate } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { fetchWeek, fetchWeeks, createWeek, saveWeekQuote, fetchWeekSlotTargets, saveWeekSlotTargets } from '../api/weeks'
import { fetchDefaultDayTags, saveDefaultDayTags, fetchAllTags, fetchDefaultQuote, saveDefaultQuote, fetchSlotRegistry, saveSlotRegistry, fetchDefaultSlotTargets, saveDefaultSlotTargets } from '../api/config'
import { TagPicker } from '../components/TagPicker'
import WeekLayout from '../components/WeekLayout'

const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

const IMPLICIT_DAY_TAGS: Record<number, string[]> = {
  1: ['mon', 'weekday'],
  2: ['tue', 'weekday'],
  3: ['wed', 'weekday'],
  4: ['thu', 'weekday'],
  5: ['fri', 'weekday'],
  6: ['sat', 'weekend'],
  7: ['sun', 'weekend'],
}

function nextMonday(): string {
  const d = new Date()
  const day = d.getDay()
  const daysUntilMonday = day === 0 ? 1 : 8 - day
  d.setDate(d.getDate() + daysUntilMonday)
  return d.toISOString().slice(0, 10)
}

// ── DefaultSection wrapper ────────────────────────────────────────────────────

function DefaultSection({ title, description, view, editor, onEditStart, onSave }: {
  title: string
  description?: string
  view: React.ReactNode
  editor: React.ReactNode
  onEditStart: () => void
  onSave: () => Promise<void>
}) {
  const [editing, setEditing] = useState(false)
  const [confirming, setConfirming] = useState(false)
  const [saving, setSaving] = useState(false)

  const handleEdit = () => { onEditStart(); setEditing(true) }

  const handleSave = async () => {
    setSaving(true)
    try {
      await onSave()
      setEditing(false)
      setConfirming(false)
    } finally {
      setSaving(false)
    }
  }

  const handleCancel = () => { setEditing(false); setConfirming(false) }

  return (
    <section>
      <div className="flex items-baseline justify-between mb-1">
        <h2 className="font-libertinus-sans text-lg font-semibold">{title}</h2>
        {!editing && (
          <button onClick={handleEdit} className="text-xs text-base-content/40 hover:text-base-content">Edit</button>
        )}
      </div>
      {description && <p className="text-xs text-base-content/50 mb-3">{description}</p>}
      {editing ? (
        <>
          {editor}
          <div className="mt-3 flex items-center gap-3">
            <button onClick={() => setConfirming(true)}
              className="text-sm font-medium hover:text-base-content">Save</button>
            <button onClick={handleCancel}
              className="text-sm text-base-content/40 hover:text-base-content">Cancel</button>
          </div>
        </>
      ) : (
        <div>{view}</div>
      )}

      {confirming && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/30" onClick={() => setConfirming(false)}>
          <div className="bg-base-100 rounded-xl shadow-xl px-8 py-6 flex flex-col gap-4 min-w-64" onClick={e => e.stopPropagation()}>
            <p className="font-libertinus-sans font-semibold">Save changes to {title}?</p>
            <div className="flex gap-3 justify-end">
              <button onClick={() => setConfirming(false)}
                className="px-3 py-1.5 text-sm text-base-content/50 hover:text-base-content">Cancel</button>
              <button onClick={handleSave} disabled={saving}
                className="px-3 py-1.5 rounded-lg bg-base-content text-base-100 text-sm font-medium disabled:opacity-50">
                {saving ? 'Saving…' : 'Save'}
              </button>
            </div>
          </div>
        </div>
      )}
    </section>
  )
}

// ── Read-only views ───────────────────────────────────────────────────────────

function QuoteView({ text, author }: { text: string; author: string }) {
  if (!text) return <p className="text-sm text-base-content/30 italic">(none set)</p>
  return (
    <div>
      <p className="text-sm font-libertinus italic">"{text}"</p>
      {author && <p className="text-xs text-base-content/50 mt-1">— {author}</p>}
    </div>
  )
}

function SlotRegistryView({ data }: { data: Record<string, unknown> }) {
  const entries = Object.entries(data)
  if (!entries.length) return <p className="text-sm text-base-content/30 italic">(none)</p>
  return (
    <div className="flex flex-col gap-0.5">
      {entries.map(([key, cfg]) => {
        const c = cfg as Record<string, unknown>
        return (
          <div key={key} className="flex gap-3 text-sm">
            <span className="font-mono text-base-content/60 w-36 shrink-0">{key}</span>
            <span>{String(c.label ?? '')}</span>
          </div>
        )
      })}
    </div>
  )
}

function SlotTargetsView({ data }: { data: Record<string, unknown> }) {
  const entries = Object.entries(data)
  if (!entries.length) return <p className="text-sm text-base-content/30 italic">(none)</p>
  return (
    <div className="grid text-sm gap-x-3 gap-y-0.5 w-1/2" style={{ gridTemplateColumns: 'repeat(3, 1fr)' }}>
      {entries.map(([key, cfg]) => {
        const c = cfg as Record<string, unknown>
        const target = c.target != null ? String(c.target) : ''
        return (
          <>
            <span key={`k-${key}`} className="font-mono text-base-content/60">{key}</span>
            <span key={`l-${key}`}>{String(c.label ?? '')}</span>
            <span key={`t-${key}`} className="text-base-content/40 tabular-nums">{target}</span>
          </>
        )
      })}
    </div>
  )
}

function TagChip({ label, implicit }: { label: string; implicit?: boolean }) {
  return (
    <span className={`inline-flex items-center px-1.5 py-0.5 rounded-md border text-xs font-libertinus-sans ${implicit ? 'bg-base-200 border-base-300 text-base-content/30' : 'bg-base-200 border-base-300 text-base-content/70'}`}>
      {label}
    </span>
  )
}

function DayTagsView({ tags }: { tags: Record<string, string[]> }) {
  return (
    <div className="flex flex-col gap-2">
      {DAY_NAMES.map((name, i) => {
        const dow = i + 1
        const implicit = IMPLICIT_DAY_TAGS[dow]
        const custom = (tags?.[String(dow)] ?? []).filter(t => !implicit.includes(t))
        return (
          <div key={i} className="flex gap-3 items-center">
            <span className="w-20 text-sm text-base-content/60 font-libertinus-sans shrink-0">{name}</span>
            <div className="flex flex-wrap gap-1">
              {implicit.map(t => <TagChip key={t} label={t} implicit />)}
              {custom.map(t => <TagChip key={t} label={t} />)}
            </div>
          </div>
        )
      })}
    </div>
  )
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

function SlotRegistryEditor({ data, onChange }: { data: Record<string, unknown>; onChange: (d: Record<string, unknown>) => void }) {
  const [rows, setRows] = useState<RegistryRow[]>(() => registryFromData(data))

  const update = (next: RegistryRow[]) => { setRows(next); onChange(registryToData(next)) }
  const remove = (i: number) => update(rows.filter((_, j) => j !== i))
  const add = () => update([...rows, { key: '', label: '', offers: '' }])
  const set = (i: number, patch: Partial<RegistryRow>) =>
    update(rows.map((r, j) => j === i ? { ...r, ...patch } : r))

  return (
    <div>
      <div className="grid gap-1" style={{ gridTemplateColumns: '10rem 1fr 1fr auto' }}>
        <span className="text-xs font-medium text-base-content/40 pb-1">Key</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Label</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Offers (space-separated)</span>
        <span />
        {rows.map((r, i) => (
          <>
            <input key={`k${i}`} value={r.key} onChange={e => set(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`l${i}`} value={r.label} onChange={e => set(i, { label: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`o${i}`} value={r.offers} onChange={e => set(i, { offers: e.target.value })}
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

// ── Slot Targets Editor ───────────────────────────────────────────────────────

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

function SlotTargetsEditor({ data, onChange }: { data: Record<string, unknown>; onChange: (d: Record<string, unknown>) => void }) {
  const [rows, setRows] = useState<TargetRow[]>(() => targetsFromData(data))

  useEffect(() => { setRows(targetsFromData(data)) }, [data])

  const update = (next: TargetRow[]) => { setRows(next); onChange(targetsToData(next)) }
  const remove = (i: number) => update(rows.filter((_, j) => j !== i))
  const add = () => update([...rows, { key: '', label: '', tags: '', target: '', important: false }])
  const set = (i: number, patch: Partial<TargetRow>) =>
    update(rows.map((r, j) => j === i ? { ...r, ...patch } : r))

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
            <input key={`k${i}`} value={r.key} onChange={e => set(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`l${i}`} value={r.label} onChange={e => set(i, { label: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`t${i}`} value={r.tags} onChange={e => set(i, { tags: e.target.value })}
              placeholder="e.g. chores"
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`tg${i}`} value={r.target} onChange={e => set(i, { target: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <div key={`imp${i}`} className="flex justify-center">
              <input type="checkbox" checked={r.important} onChange={e => set(i, { important: e.target.checked })}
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

// ── Week Dropdown ─────────────────────────────────────────────────────────────

function WeekDropdown({ weeks, selectedDate }: { weeks: WeekSummary[]; selectedDate: string | undefined }) {
  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLDivElement>(null)
  const navigate = useNavigate()
  const sorted = [...weeks].sort((a, b) => b.start_date.localeCompare(a.start_date))
  const selected = weeks.find(w => w.start_date === selectedDate)

  useEffect(() => {
    const handler = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('mousedown', handler)
    return () => document.removeEventListener('mousedown', handler)
  }, [])

  return (
    <div ref={ref} className="relative">
      <button onClick={() => setOpen(o => !o)}
        className="border border-base-300 rounded-lg px-2 py-1 text-sm font-libertinus-sans bg-base-100 flex items-center gap-2 whitespace-nowrap hover:border-base-content/40">
        <span>{selected ? `${selected.start_date} – ${selected.end_date}` : 'Select week'}</span>
        <span className="text-base-content/40 text-xs">▾</span>
      </button>
      {open && (
        <div className="absolute top-full mt-1 left-0 z-10 bg-base-100 border border-base-300 rounded-lg shadow-lg flex flex-col gap-0.5 p-1 max-h-64 overflow-y-auto">
          {sorted.map(w => (
            <button key={w.start_date}
              onClick={() => { navigate(`/week/${w.start_date}/admin`); setOpen(false) }}
              className={`px-3 py-1.5 rounded-md text-sm font-libertinus-sans whitespace-nowrap text-left hover:bg-base-200 ${w.start_date === selectedDate ? 'bg-base-200' : ''}`}>
              {w.start_date} – {w.end_date}
            </button>
          ))}
        </div>
      )}
    </div>
  )
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function AdminPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const qc = useQueryClient()

  // ── Global queries ──────────────────────────────────────────────────────────
  const { data: weeks } = useQuery({ queryKey: ['weeks'], queryFn: fetchWeeks })
  const { data: defaultTags } = useQuery({ queryKey: ['default-day-tags'], queryFn: fetchDefaultDayTags })
  const { data: defaultQuote } = useQuery({ queryKey: ['default-quote'], queryFn: fetchDefaultQuote })
  const { data: slotRegistry } = useQuery({ queryKey: ['slot-registry'], queryFn: fetchSlotRegistry })
  const { data: defaultSlotTargets } = useQuery({ queryKey: ['default-slot-targets'], queryFn: fetchDefaultSlotTargets })
  const { data: allTags = [] } = useQuery({ queryKey: ['tags'], queryFn: fetchAllTags })

  // ── Draft state for defaults (populated on Edit, committed on confirm) ──────
  const [draftQuoteText, setDraftQuoteText] = useState('')
  const [draftQuoteAuthor, setDraftQuoteAuthor] = useState('')
  const draftRegistry = useRef<Record<string, unknown>>({})
  const draftTargets = useRef<Record<string, unknown>>({})
  const [draftDayTags, setDraftDayTags] = useState<Record<string, string[]>>({})

  // ── Week-specific queries ───────────────────────────────────────────────────
  const { data: weekData } = useQuery({
    queryKey: ['week', startDate],
    queryFn: () => fetchWeek(startDate!),
    enabled: !!startDate,
  })
  const { data: weekSlotTargets } = useQuery({
    queryKey: ['week-slot-targets', startDate],
    queryFn: () => fetchWeekSlotTargets(startDate!),
    enabled: !!startDate,
  })

  // ── Week quote state (auto-save) ────────────────────────────────────────────
  const [weekQuoteText, setWeekQuoteText] = useState('')
  const [weekQuoteAuthor, setWeekQuoteAuthor] = useState('')
  const weekQuoteTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => {
    setWeekQuoteText(weekData?.quote?.text ?? '')
    setWeekQuoteAuthor(weekData?.quote?.author ?? '')
  }, [weekData?.quote?.text, weekData?.quote?.author])

  const saveWeekQuoteFn = (text: string, author: string) => {
    if (!startDate) return
    if (weekQuoteTimer.current) clearTimeout(weekQuoteTimer.current)
    weekQuoteTimer.current = setTimeout(() => saveWeekQuote(startDate, text, author), 600)
  }

  // ── Week creation ───────────────────────────────────────────────────────────
  const [newDate, setNewDate] = useState(nextMonday)
  const weekExists = (weeks ?? []).some(w => w.start_date === newDate)
  const [creating, setCreating] = useState(false)
  const [createError, setCreateError] = useState<string | null>(null)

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

  return (
    <WeekLayout>
      <div className="h-full overflow-y-auto">
        <div className="min-h-full grid grid-cols-2 divide-x divide-base-300">

          {/* ── Left: Defaults ───────────────────────────────────────── */}
          <div className="p-8 flex flex-col gap-10">

            {/* Default Quote */}
            <DefaultSection
              title="Default Quote"
              view={<QuoteView text={defaultQuote?.text ?? ''} author={defaultQuote?.author ?? ''} />}
              editor={
                <div className="flex flex-col gap-2">
                  <textarea value={draftQuoteText} onChange={e => setDraftQuoteText(e.target.value)}
                    placeholder="Quote text…" rows={3}
                    className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus bg-base-100 resize-none outline-none focus:border-base-content/40" />
                  <input value={draftQuoteAuthor} onChange={e => setDraftQuoteAuthor(e.target.value)}
                    placeholder="Author…"
                    className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus-sans bg-base-100 outline-none focus:border-base-content/40" />
                </div>
              }
              onEditStart={() => {
                setDraftQuoteText(defaultQuote?.text ?? '')
                setDraftQuoteAuthor(defaultQuote?.author ?? '')
              }}
              onSave={async () => {
                await saveDefaultQuote(draftQuoteText, draftQuoteAuthor)
                qc.invalidateQueries({ queryKey: ['default-quote'] })
              }}
            />

            {/* Default Slot Targets */}
            <DefaultSection
              title="Default Slot Targets"
              description="Week slot definitions — default for all weeks."
              view={<SlotTargetsView data={defaultSlotTargets ?? {}} />}
              editor={
                <SlotTargetsEditor
                  data={defaultSlotTargets ?? {}}
                  onChange={d => { draftTargets.current = d }}
                />
              }
              onEditStart={() => { draftTargets.current = defaultSlotTargets ?? {} }}
              onSave={async () => {
                await saveDefaultSlotTargets(draftTargets.current)
                qc.invalidateQueries({ queryKey: ['default-slot-targets'] })
              }}
            />

            {/* Default Day Tags */}
            <DefaultSection
              title="Default Day Tags"
              view={<DayTagsView tags={defaultTags ?? {}} />}
              editor={
                <div className="flex flex-col gap-4">
                  {DAY_NAMES.map((name, i) => {
                    const dow = i + 1
                    const implicit = IMPLICIT_DAY_TAGS[dow]
                    const custom = (draftDayTags[String(dow)] ?? []).filter(t => !implicit.includes(t))
                    const customOptions = allTags.filter(t => !implicit.includes(t))
                    return (
                      <div key={dow} className="flex items-start gap-4">
                        <span className="text-sm font-libertinus-sans w-20 pt-1 text-base-content/60">{name}</span>
                        <div className="flex flex-wrap gap-1 items-center">
                          {implicit.map(t => <TagChip key={t} label={t} implicit />)}
                          <TagPicker label="" values={custom} options={customOptions}
                            onChange={(tags: string[]) =>
                              setDraftDayTags(prev => ({ ...prev, [String(dow)]: tags }))
                            } />
                        </div>
                      </div>
                    )
                  })}
                </div>
              }
              onEditStart={() => setDraftDayTags(defaultTags ?? {})}
              onSave={async () => {
                await saveDefaultDayTags(draftDayTags)
                qc.invalidateQueries({ queryKey: ['default-day-tags'] })
              }}
            />

            {/* Slot Registry */}
            <DefaultSection
              title="Slot Registry"
              description="Day insertion slots — universal across all weeks. Offers = tags injected when the slot is active."
              view={<SlotRegistryView data={slotRegistry ?? {}} />}
              editor={
                <SlotRegistryEditor
                  data={slotRegistry ?? {}}
                  onChange={d => { draftRegistry.current = d }}
                />
              }
              onEditStart={() => { draftRegistry.current = slotRegistry ?? {} }}
              onSave={async () => {
                await saveSlotRegistry(draftRegistry.current)
                qc.invalidateQueries({ queryKey: ['slot-registry'] })
              }}
            />

          </div>

          {/* ── Right: Week-specific ─────────────────────────────────── */}
          <div className="p-8 flex flex-col gap-10">

            {/* Weeks */}
            <section>
              <h2 className="font-libertinus-sans text-lg font-semibold mb-4">Weeks</h2>
              <div className="flex items-center gap-3 flex-wrap">
                <WeekDropdown weeks={weeks ?? []} selectedDate={startDate} />
                <input type="date" value={newDate} onChange={e => setNewDate(e.target.value)}
                  className="border border-base-300 rounded-lg px-2 py-1 text-sm bg-base-100" />
                <button onClick={handleCreate} disabled={creating || weekExists}
                  className="px-3 py-1.5 rounded-lg bg-base-content text-base-100 text-sm font-libertinus-sans font-medium disabled:opacity-50">
                  {creating ? 'Creating…' : 'Create Week'}
                </button>
                {weekExists && <span className="text-base-content/40 text-sm">already exists</span>}
                {!weekExists && createError && <span className="text-error text-sm">{createError}</span>}
              </div>
            </section>

            {startDate ? (
              <>
                {/* Week Quote */}
                <section>
                  <h2 className="font-libertinus-sans text-lg font-semibold mb-1">{startDate}</h2>
                  <p className="text-xs text-base-content/50 mb-4">Week-specific overrides</p>
                  <h3 className="font-libertinus-sans font-semibold mb-3">Quote</h3>
                  <div className="flex flex-col gap-2">
                    <textarea value={weekQuoteText}
                      onChange={e => { setWeekQuoteText(e.target.value); saveWeekQuoteFn(e.target.value, weekQuoteAuthor) }}
                      placeholder="Quote text… (leave blank to use default)"
                      rows={3}
                      className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus bg-base-100 resize-none outline-none focus:border-base-content/40" />
                    <input value={weekQuoteAuthor}
                      onChange={e => { setWeekQuoteAuthor(e.target.value); saveWeekQuoteFn(weekQuoteText, e.target.value) }}
                      placeholder="Author…"
                      className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus-sans bg-base-100 outline-none focus:border-base-content/40" />
                  </div>
                </section>

                {/* Per-week Slot Targets override */}
                <section>
                  <h3 className="font-libertinus-sans font-semibold mb-1">Slot Targets</h3>
                  <p className="text-xs text-base-content/50 mb-3">Override default slot targets for this week only. Empty = inherit defaults.</p>
                  <SlotTargetsEditor
                    data={weekSlotTargets ?? {}}
                    onChange={targets => saveWeekSlotTargets(startDate, targets)}
                  />
                </section>
              </>
            ) : (
              <p className="text-sm text-base-content/40">Select a week to edit.</p>
            )}
          </div>

        </div>
      </div>
    </WeekLayout>
  )
}
