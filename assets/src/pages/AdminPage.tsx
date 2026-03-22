import React, { useState, useRef, useEffect } from 'react'
import { useParams, useNavigate } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { fetchWeeks, createWeek } from '../api/weeks'
import { fetchDefaultDayTags, saveDefaultDayTags, fetchAllTags, fetchDefaultQuote, saveDefaultQuote, fetchSlotTracks, saveSlotTracks, fetchDefaultSlotTargets, saveDefaultSlotTargets } from '../api/config'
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

// ── Generic keyed-row view + editor ──────────────────────────────────────────

type ColSpec = {
  field: string; header: string; width: string
  mono?: boolean; required?: boolean
  renderView?: (value: string) => React.ReactNode
}
type KRow = { key: string } & Record<string, string>

function KeyedRowView({ rows, columns }: { rows: KRow[]; columns: ColSpec[] }) {
  if (!rows.length) return <p className="text-sm text-base-content/30 italic">(none)</p>
  const cols = `8rem ${columns.map(c => c.width).join(' ')}`
  return (
    <div className="grid w-fit gap-y-0.5 gap-x-3 items-baseline" style={{ gridTemplateColumns: cols }}>
      {rows.map(r => (
        <React.Fragment key={r.key}>
          <span className="font-mono text-sm text-base-content/60">{r.key}</span>
          {columns.map(col => (
            <span key={col.field} className={col.mono ? 'font-mono text-xs text-base-content/60' : 'text-sm'}>
              {col.renderView ? col.renderView(r[col.field] ?? '') : (r[col.field] ?? '')}
            </span>
          ))}
        </React.Fragment>
      ))}
    </div>
  )
}

function KeyedRowEditor({ rows: initialRows, columns, onChange, onValidChange, addLabel = '+ Add' }: {
  rows: KRow[]; columns: ColSpec[]
  onChange: (rows: KRow[]) => void; onValidChange?: (valid: boolean) => void
  addLabel?: string
}) {
  const [rows, setRows] = useState<KRow[]>(initialRows)
  const update = (next: KRow[]) => {
    setRows(next); onChange(next)
    onValidChange?.(next.every(r => columns.filter(c => c.required).every(c => (r[c.field] ?? '').trim() !== '')))
  }
  const remove = (i: number) => update(rows.filter((_, j) => j !== i))
  const set = (i: number, patch: Partial<KRow>) => update(rows.map((r, j) => j === i ? { ...r, ...patch } : r))
  const add = () => update([...rows, { key: '', ...Object.fromEntries(columns.map(c => [c.field, ''])) }])
  const cols = `8rem ${columns.map(c => c.width).join(' ')} auto`
  return (
    <div>
      <div className="grid gap-1 items-center" style={{ gridTemplateColumns: cols }}>
        <span className="text-xs font-medium text-base-content/40 pb-1">Key</span>
        {columns.map(col => <span key={col.field} className="text-xs font-medium text-base-content/40 pb-1">{col.header}</span>)}
        <span />
        {rows.map((r, i) => (
          <React.Fragment key={i}>
            <input value={r.key} onChange={e => set(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40" />
            {columns.map(col => (
              <input key={col.field} value={r[col.field] ?? ''} onChange={e => set(i, { [col.field]: e.target.value })}
                className={`border rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40 ${col.mono ? 'font-mono' : ''} ${col.required && !(r[col.field] ?? '').trim() ? 'border-error' : 'border-base-300'}`} />
            ))}
            <button onClick={() => remove(i)} className="text-base-content/30 hover:text-error text-lg leading-none px-1">×</button>
          </React.Fragment>
        ))}
      </div>
      <button onClick={add} className="mt-1 text-xs text-base-content/40 hover:text-base-content">{addLabel}</button>
    </div>
  )
}

// ── Slot Tracks ───────────────────────────────────────────────────────────────

const TRACK_COLS: ColSpec[] = [
  { field: 'label', header: 'Label', width: '9rem', required: true },
  { field: 'offers', header: 'Offers', width: '1fr', mono: true,
    renderView: (v) => v ? <div className="flex flex-wrap gap-1">{v.split(/\s+/).filter(Boolean).map(o => <TagChip key={o} label={o} />)}</div> : <></> },
]

function tracksFromData(data: Record<string, unknown>): KRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>
    return { key, label: String(c.label ?? ''), offers: ((c.offers as string[] | undefined) ?? []).join(' '), _scope: String((c.scope as string | undefined) ?? 'day') }
  })
}

function tracksToData(rows: KRow[]): Record<string, unknown> {
  return Object.fromEntries(rows.map(r => [r.key, { label: r.label, scope: r._scope || 'day', offers: r.offers.trim().split(/\s+/).filter(Boolean) }]))
}

// ── Scheduling Targets ────────────────────────────────────────────────────────

const TARGET_COLS: ColSpec[] = [
  { field: 'label', header: 'Label', width: '9rem' },
  { field: 'target', header: 'Target', width: '6rem', mono: true },
]

function targetsFromData(data: Record<string, unknown>): KRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>
    return { key, label: String(c.label ?? ''), target: String(c.target ?? '') }
  })
}

function targetsToData(rows: KRow[]): Record<string, unknown> {
  return Object.fromEntries(rows.map(r => {
    const entry: Record<string, unknown> = { label: r.label }
    if (r.target.trim() !== '') entry.target = r.target.trim()
    return [r.key, entry]
  }))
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
  const { data: slotTracks } = useQuery({ queryKey: ['slot-tracks'], queryFn: fetchSlotTracks })
  const { data: schedulingTargets } = useQuery({ queryKey: ['default-slot-targets'], queryFn: fetchDefaultSlotTargets })
  const { data: allTags = [] } = useQuery({ queryKey: ['tags'], queryFn: fetchAllTags })

  // ── Draft state for defaults (populated on Edit, committed on confirm) ──────
  const [draftQuoteText, setDraftQuoteText] = useState('')
  const [draftQuoteAuthor, setDraftQuoteAuthor] = useState('')
  const draftTrackRows = useRef<KRow[]>([])
  const stashedWeekRows = useRef<KRow[]>([])
  const [tracksValid, setTracksValid] = useState(true)
  const draftTargetRows = useRef<KRow[]>([])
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
              view={<KeyedRowView rows={targetsFromData(schedulingTargets ?? {})} columns={TARGET_COLS} />}
              editor={
                <KeyedRowEditor
                  rows={targetsFromData(schedulingTargets ?? {})}
                  columns={TARGET_COLS}
                  onChange={rows => { draftTargetRows.current = rows }}
                  addLabel="+ Add target"
                />
              }
              onEditStart={() => { draftTargetRows.current = targetsFromData(schedulingTargets ?? {}) }}
              onSave={async () => {
                await saveDefaultSlotTargets(targetsToData(draftTargetRows.current))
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

            {/* Slot Tracks */}
            <DefaultSection
              title="Slot Tracks"
              view={<KeyedRowView rows={tracksFromData(slotTracks ?? {}).filter(r => r._scope !== 'week')} columns={TRACK_COLS} />}
              editor={
                <KeyedRowEditor
                  rows={tracksFromData(slotTracks ?? {}).filter(r => r._scope !== 'week')}
                  columns={TRACK_COLS}
                  onChange={rows => { draftTrackRows.current = rows }}
                  onValidChange={setTracksValid}
                  addLabel="+ Add slot"
                />
              }
              canSave={tracksValid}
              onEditStart={() => {
                const all = tracksFromData(slotTracks ?? {})
                stashedWeekRows.current = all.filter(r => r._scope === 'week')
                draftTrackRows.current = all.filter(r => r._scope !== 'week')
                setTracksValid(true)
              }}
              onSave={async () => {
                await saveSlotTracks(tracksToData([...stashedWeekRows.current, ...draftTrackRows.current]))
                qc.invalidateQueries({ queryKey: ['slot-tracks'] })
              }}
            />

          </div>

        </div>
      </div>
    </WeekLayout>
  )
}
