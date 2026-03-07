import { useParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { useState, useEffect, useRef } from 'react'
import type { ReactNode } from 'react'
import { Tag } from 'lucide-react'
import { fetchWeek, fetchWeeks } from '../api/weeks'
import WeekLayout from '../components/WeekLayout'
import type { Week, Day, SlotTypeCfg, SlotRegistryCfg, Task } from '../types'

// ── Helpers ───────────────────────────────────────────────────────────────────

function sorted<T extends { order_key: string }>(items: T[]): T[] {
  return [...items].sort((a, b) => a.order_key.localeCompare(b.order_key))
}

const DAY_ABBREVS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']

// ── Shared column shell ───────────────────────────────────────────────────────

function Column({ label, badge, children }: {
  label: string
  badge?: ReactNode
  children: ReactNode
}) {
  return (
    <div className="relative flex flex-col border border-base-300 rounded-lg flex-1">
      <div className="flex items-center gap-2 px-3 py-2 border-b border-base-300 shrink-0">
        <span className="font-medium text-sm flex-1">{label}</span>
        {badge}
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">
        {children}
      </div>
    </div>
  )
}

// ── Inbox ─────────────────────────────────────────────────────────────────────

function InboxPanel({ week, label }: { week: Week | undefined; label: string }) {
  const inbox = week?.week_slots.find(s => s.slot_type === 'inbox')
  const tasks = inbox?.tasks ?? []
  const slotTypes = week?.config.slot_targets ?? {}

  const grouped = tasks.reduce<Record<string, Task[]>>((acc, t) => {
    const key = t.short_name ?? 'inbox'
    ;(acc[key] ??= []).push(t)
    return acc
  }, {})
  const sections = Object.entries(grouped).sort(([a], [b]) =>
    (a === 'inbox' ? '' : a).localeCompare(b === 'inbox' ? '' : b)
  )

  const badge = tasks.length > 0
    ? <span className="badge badge-sm badge-warning">+{tasks.length}</span>
    : undefined

  return (
    <Column label={label} badge={badge}>
      {tasks.length === 0
        ? <div className="text-sm text-base-content/30 italic">empty</div>
        : <div className="space-y-3">
            {sections.map(([section, sectionTasks]) => (
              <div key={section}>
                {section !== 'inbox' && (
                  <div className="text-xs font-semibold uppercase tracking-wider text-base-content/40 mb-1.5">
                    {slotTypes[section]?.label ?? section}
                  </div>
                )}
                <ul className="space-y-0.5">
                  {sorted(sectionTasks).map(t => (
                    <li key={t.id} className="text-sm flex items-baseline gap-1.5">
                      <span className="text-base-content/25 shrink-0">·</span>
                      <span>
                        {t.text}
                        {t.tags?.length > 0 && (
                          <span className="inline-flex flex-wrap gap-1 ml-1.5">
                            {t.tags.map(tag => (
                              <span key={tag} className="badge badge-xs badge-ghost font-mono">{tag}</span>
                            ))}
                          </span>
                        )}
                      </span>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
          </div>
      }
    </Column>
  )
}

// ── Day column ────────────────────────────────────────────────────────────────

function DayColumn({ day, slotRegistry, openTagDay, setOpenTagDay }: {
  day: Day
  slotRegistry: Record<string, SlotRegistryCfg>
  openTagDay: number | null
  setOpenTagDay: (id: number | null) => void
}) {
  const showTags = openTagDay === day.id
  const availableSlots = day.slot_order
    .map(name => [name, slotRegistry[name]] as [string, SlotRegistryCfg])
    .filter(([, cfg]) => cfg != null)
  const insertionsByName = Object.fromEntries(day.insertions.map(ins => [ins.name, ins]))
  const empty = availableSlots.length === 0

  const hasPopup = day.tags.length > 0 || day.agenda_items.length > 0
  const popupRef = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!showTags) return
    const handler = (e: MouseEvent) => {
      if (popupRef.current && !popupRef.current.contains(e.target as Node)) {
        setOpenTagDay(null)
      }
    }
    document.addEventListener('mousedown', handler)
    return () => document.removeEventListener('mousedown', handler)
  }, [showTags, setOpenTagDay])

  const tagToggle = hasPopup ? (
    <div className="relative" ref={popupRef}>
      <button
        onClick={() => setOpenTagDay(showTags ? null : day.id)}
        className={`cursor-pointer rounded transition-colors ${showTags ? 'text-base-content/70' : 'text-base-content/25 hover:text-base-content/50'}`}
      >
        <Tag size={12} />
      </button>
      {showTags && (
        <div className="absolute -right-2 top-5 z-50 w-max max-w-48">
          <div className="bg-base-100 border border-base-300 rounded-2xl shadow-lg px-2.5 py-2 flex flex-col gap-2">
            {day.agenda_items.length > 0 && (
              <div>
                <div className="text-[10px] font-semibold uppercase tracking-wider text-base-content/40 mb-1">agenda</div>
                <ul className="space-y-0.5">
                  {day.agenda_items.map((item, i) => (
                    <li key={i} className={`text-xs leading-tight${item.bold ? ' font-semibold' : ''}`}>{item.text}</li>
                  ))}
                </ul>
              </div>
            )}
            {day.tags.length > 0 && (
              <div>
                <div className="text-[10px] font-semibold uppercase tracking-wider text-base-content/40 mb-1">tags</div>
                <div className="flex flex-wrap gap-1">
                  {day.tags.map(tag => (
                    <span key={tag} className="badge badge-xs badge-ghost font-mono text-[10px]">{tag}</span>
                  ))}
                </div>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  ) : undefined

  return (
    <Column label={DAY_ABBREVS[day.day_of_week - 1]} badge={tagToggle}>
      {empty && <div className="text-xs text-base-content/25 italic text-center py-1">—</div>}

      <div className="space-y-2">
        {availableSlots.map(([name, cfg]) => {
          const ins = insertionsByName[name]
          const tasks: Task[] = ins?.tasks ?? []
          return (
            <div key={name}>
              <div className="text-[10px] font-semibold uppercase tracking-wide text-base-content/40 mb-0.5">
                {cfg.label ?? name}
              </div>
              {tasks.length === 0
                ? <div className="text-xs text-base-content/25 italic">empty</div>
                : (
                  <ul className="space-y-0.5">
                    {sorted(tasks).map(t => (
                      <li key={t.id} className={`text-xs leading-tight flex gap-1${t.important ? ' font-semibold' : ''}`}>
                        <span className="text-base-content/25 shrink-0">·</span>{t.text}
                      </li>
                    ))}
                  </ul>
                )
              }
            </div>
          )
        })}
      </div>
    </Column>
  )
}


// ── Page ──────────────────────────────────────────────────────────────────────

export default function WeekPlannerPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const [openTagDay, setOpenTagDay] = useState<number | null>(null)

  const { data: week, isLoading, isError } = useQuery({
    queryKey: ['weeks', startDate],
    queryFn: () => fetchWeek(startDate!),
    enabled: !!startDate,
  })

  const { data: allWeeks } = useQuery({ queryKey: ['weeks'], queryFn: fetchWeeks })
  const sortedWeeks = [...(allWeeks ?? [])].sort((a, b) => a.start_date.localeCompare(b.start_date))
  const idx = sortedWeeks.findIndex(w => w.start_date === startDate)
  const nextStartDate = idx !== -1 && idx < sortedWeeks.length - 1 ? sortedWeeks[idx + 1].start_date : null

  const { data: nextWeek } = useQuery({
    queryKey: ['weeks', nextStartDate],
    queryFn: () => fetchWeek(nextStartDate!),
    enabled: !!nextStartDate,
  })

  return (
    <WeekLayout>
      <div className="flex h-full overflow-hidden gap-2 p-4">
        {isLoading && <div className="text-base-content/40 text-sm">Loading…</div>}
        {isError && <div className="text-error text-sm">Failed to load week.</div>}
        {week && (
          <>
            <InboxPanel week={week} label="Inbox" />
            {week.days.map(day => (
              <DayColumn key={day.id} day={day} slotRegistry={week.config.slot_registry ?? {}} openTagDay={openTagDay} setOpenTagDay={setOpenTagDay} />
            ))}
            <InboxPanel week={nextWeek} label="Next week" />
          </>
        )}
      </div>
    </WeekLayout>
  )
}
