import { useState, useRef, useEffect } from 'react'
import { useParams, useNavigate } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { fetchWeeks, createWeek } from '../api/weeks'
import { fetchDefaultDayTags, saveDefaultDayTags, fetchAllTags, fetchDefaultQuote, saveDefaultQuote, fetchSlotRegistry, saveSlotRegistry, fetchDefaultSlotTargets, saveDefaultSlotTargets } from '../api/config'
import type { WeekSummary } from '../types'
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

function DefaultSection({ title, description, view, editor, onEditStart, onSave, canSave = true }: {
  title: string
  description?: string
  view: React.ReactNode
  editor: React.ReactNode
  onEditStart: () => void
  onSave: () => Promise<void>
  canSave?: boolean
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
            <button onClick={() => setConfirming(true)} disabled={!canSave}
              className="text-sm font-medium hover:text-base-content disabled:opacity-30 disabled:cursor-not-allowed">Save</button>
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

// ── Unified Slot Registry Editor ──────────────────────────────────────────────

type RegistryRow = {
  key: string; label: string; scope: 'day' | 'week'; offers: string
}

function registryFromData(data: Record<string, unknown>): RegistryRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>
    const offers = (c.offers as string[] | undefined) ?? []
    const scope = (c.scope as string | undefined) === 'week' ? 'week' : 'day'
    return { key, label: String(c.label ?? ''), scope, offers: offers.join(' ') }
  })
}

function registryToData(rows: RegistryRow[]): Record<string, unknown> {
  return Object.fromEntries(rows.map(r => {
    const offers = r.offers.trim().split(/\s+/).filter(Boolean)
    return [r.key, { label: r.label, scope: r.scope, offers }]
  }))
}

function SlotRegistryView({ data }: { data: Record<string, unknown> }) {
  const entries = Object.entries(data)
  if (!entries.length) return <p className="text-sm text-base-content/30 italic">(none)</p>
  const day = entries.filter(([, c]) => (c as Record<string, unknown>).scope !== 'week')
  const week = entries.filter(([, c]) => (c as Record<string, unknown>).scope === 'week')
  return (
    <div className="flex flex-col gap-4">
      {[['Day slots', day], ['Week slots', week]].map(([heading, rows]) => (
        <div key={heading as string}>
          <p className="text-xs font-medium text-base-content/40 mb-1">{heading as string}</p>
          <div className="flex flex-col gap-0.5">
            {(rows as [string, unknown][]).map(([key, cfg]) => {
              const c = cfg as Record<string, unknown>
              const offers = (c.offers as string[] | undefined) ?? []
              return (
                <div key={key} className="flex gap-3 text-sm items-baseline flex-wrap">
                  <span className="font-mono text-base-content/60 w-32 shrink-0">{key}</span>
                  <span className="w-32 shrink-0">{String(c.label ?? '')}</span>
                  {offers.length > 0 && <div className="flex flex-wrap gap-1">{offers.map(o => <TagChip key={o} label={o} />)}</div>}
                </div>
              )
            })}
          </div>
        </div>
      ))}
    </div>
  )
}

function SlotRegistryEditor({ data, onChange, onValidChange }: { data: Record<string, unknown>; onChange: (d: Record<string, unknown>) => void; onValidChange?: (valid: boolean) => void }) {
  const [rows, setRows] = useState<RegistryRow[]>(() => registryFromData(data))

  const update = (next: RegistryRow[]) => {
    setRows(next)
    onChange(registryToData(next))
    onValidChange?.(next.every(r => r.label.trim() !== ''))
  }
  const remove = (i: number) => update(rows.filter((_, j) => j !== i))
  const add = () => update([...rows, { key: '', label: '', scope: 'day', offers: '' }])
  const set = (i: number, patch: Partial<RegistryRow>) =>
    update(rows.map((r, j) => j === i ? { ...r, ...patch } : r))

  const COLS = '8rem 9rem 1fr auto'

  const renderGrid = (scopeRows: RegistryRow[]) => (
    <div className="grid gap-1 items-center" style={{ gridTemplateColumns: COLS }}>
      <span className="text-xs font-medium text-base-content/40 pb-1">Key</span>
      <span className="text-xs font-medium text-base-content/40 pb-1">Label</span>
      <span className="text-xs font-medium text-base-content/40 pb-1">Offers</span>
      <span />
      {scopeRows.map((r) => {
        const i = rows.indexOf(r)
        return (
          <>
            <input key={`k${i}`} value={r.key} onChange={e => set(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`l${i}`} value={r.label} onChange={e => set(i, { label: e.target.value })}
              className={`border rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40 ${r.label.trim() === '' ? 'border-error' : 'border-base-300'}`} />
            <input key={`o${i}`} value={r.offers} onChange={e => set(i, { offers: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <button key={`d${i}`} onClick={() => remove(i)}
              className="text-base-content/30 hover:text-error text-lg leading-none px-1">×</button>
          </>
        )
      })}
    </div>
  )

  const dayRows = rows.filter(r => r.scope === 'day')
  const weekRows = rows.filter(r => r.scope === 'week')

  return (
    <div className="flex flex-col gap-4">
      <div>
        <p className="text-xs font-medium text-base-content/40 mb-1">Day slots</p>
        {renderGrid(dayRows)}
        <button onClick={() => update([...rows, { key: '', label: '', scope: 'day', offers: '' }])}
          className="mt-1 text-xs text-base-content/40 hover:text-base-content">+ Add day slot</button>
      </div>
      <div>
        <p className="text-xs font-medium text-base-content/40 mb-1">Week slots</p>
        {renderGrid(weekRows)}
        <button onClick={() => update([...rows, { key: '', label: '', scope: 'week', offers: '' }])}
          className="mt-1 text-xs text-base-content/40 hover:text-base-content">+ Add week slot</button>
      </div>
    </div>
  )
}

// ── Scheduling Targets Editor ─────────────────────────────────────────────────

type TargetRow = { key: string; label: string; target: string }

function targetsFromData(data: Record<string, unknown>): TargetRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>
    return {
      key,
      label: c.label != null ? String(c.label) : '',
      target: c.target != null ? String(c.target) : '',
    }
  })
}

function targetsToData(rows: TargetRow[]): Record<string, unknown> {
  return Object.fromEntries(rows.map(r => {
    const entry: Record<string, unknown> = { label: r.label }
    if (r.target.trim() !== '') entry.target = r.target.trim()
    return [r.key, entry]
  }))
}

function SchedulingTargetsView({ data }: { data: Record<string, unknown> }) {
  const entries = Object.entries(data)
  if (!entries.length) return <p className="text-sm text-base-content/30 italic">(none)</p>
  return (
    <div className="grid w-fit gap-y-0.5 gap-x-3 items-center" style={{ gridTemplateColumns: '8rem 1fr auto' }}>
      {entries.map(([key, cfg]) => {
        const c = cfg as Record<string, unknown>
        const label = c.label != null ? String(c.label) : ''
        const target = c.target != null ? String(c.target) : ''
        return (
          <>
            <span key={`k-${key}`} className="font-mono text-sm text-base-content/60 self-center">{key}</span>
            <span key={`l-${key}`} className="text-sm self-center">{label}</span>
            <span key={`v-${key}`} className="text-base-content/40 tabular-nums text-xs self-center">{target}</span>
          </>
        )
      })}
    </div>
  )
}

function SchedulingTargetsEditor({ data, onChange }: { data: Record<string, unknown>; onChange: (d: Record<string, unknown>) => void }) {
  const [rows, setRows] = useState<TargetRow[]>(() => targetsFromData(data))

  const update = (next: TargetRow[]) => { setRows(next); onChange(targetsToData(next)) }
  const remove = (i: number) => update(rows.filter((_, j) => j !== i))
  const set = (i: number, patch: Partial<TargetRow>) => update(rows.map((r, j) => j === i ? { ...r, ...patch } : r))

  return (
    <div>
      <div className="grid gap-1 items-center" style={{ gridTemplateColumns: '8rem 9rem 6rem auto' }}>
        <span className="text-xs font-medium text-base-content/40 pb-1">Key</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Label</span>
        <span className="text-xs font-medium text-base-content/40 pb-1">Target</span>
        <span />
        {rows.map((r, i) => (
          <>
            <input key={`k${i}`} value={r.key} onChange={e => set(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`l${i}`} value={r.label} onChange={e => set(i, { label: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40" />
            <input key={`tr${i}`} value={r.target} onChange={e => set(i, { target: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            <button key={`d${i}`} onClick={() => remove(i)}
              className="text-base-content/30 hover:text-error text-lg leading-none px-1">×</button>
          </>
        ))}
      </div>
      <button onClick={() => update([...rows, { key: '', label: '', target: '' }])}
        className="mt-2 text-xs text-base-content/40 hover:text-base-content">+ Add target</button>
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
  const { data: schedulingTargets } = useQuery({ queryKey: ['default-slot-targets'], queryFn: fetchDefaultSlotTargets })
  const { data: allTags = [] } = useQuery({ queryKey: ['tags'], queryFn: fetchAllTags })

  // ── Draft state for defaults (populated on Edit, committed on confirm) ──────
  const [draftQuoteText, setDraftQuoteText] = useState('')
  const [draftQuoteAuthor, setDraftQuoteAuthor] = useState('')
  const draftRegistry = useRef<Record<string, unknown>>({})
  const [registryValid, setRegistryValid] = useState(true)
  const draftTargets = useRef<Record<string, unknown>>({})
  const [draftDayTags, setDraftDayTags] = useState<Record<string, string[]>>({})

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

            {/* Scheduling Targets */}
            <DefaultSection
              title="Scheduling Targets"
              view={<SchedulingTargetsView data={schedulingTargets ?? {}} />}
              editor={
                <SchedulingTargetsEditor
                  data={schedulingTargets ?? {}}
                  onChange={d => { draftTargets.current = d }}
                />
              }
              onEditStart={() => { draftTargets.current = schedulingTargets ?? {} }}
              onSave={async () => {
                await saveDefaultSlotTargets(draftTargets.current)
                qc.invalidateQueries({ queryKey: ['default-slot-targets'] })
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

            {/* Slot Registry */}
            <DefaultSection
              title="Slot Registry"
              view={<SlotRegistryView data={slotRegistry ?? {}} />}
              editor={
                <SlotRegistryEditor
                  data={slotRegistry ?? {}}
                  onChange={d => { draftRegistry.current = d }}
                  onValidChange={setRegistryValid}
                />
              }
              canSave={registryValid}
              onEditStart={() => { draftRegistry.current = slotRegistry ?? {}; setRegistryValid(true) }}
              onSave={async () => {
                await saveSlotRegistry(draftRegistry.current)
                qc.invalidateQueries({ queryKey: ['slot-registry'] })
              }}
            />

          </div>

        </div>
      </div>
    </WeekLayout>
  )
}
