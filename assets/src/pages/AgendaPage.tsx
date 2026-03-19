import { useParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useRef, useState } from 'react'
import { fetchWeek } from '../api/weeks'
import { fetchAllTags } from '../api/config'
import { joinPlannerChannel, type PlannerPush } from '../api/planner_channel'
import { TaskCard } from '../components/TaskDnd'
import { DayTagsModal, IMPLICIT_DAY_TAGS } from '../components/DayTagsModal'
import WeekLayout from '../components/WeekLayout'
import type { Week, Day, Task } from '../types'

const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

// ── Column shell ──────────────────────────────────────────────────────────────

function Column({ header, subHeader, onLabelClick, children }: { header: string; subHeader: string; onLabelClick?: () => void; children: React.ReactNode }) {
  return (
    <div className="relative flex flex-col border border-base-300 rounded-lg flex-1 min-w-0">
      <div className="flex items-center gap-2 px-3 py-2 border-b border-base-300 shrink-0">
        <span
          className={`font-libertinus-sans font-bold text-base flex-1 flex items-baseline ${onLabelClick ? 'cursor-pointer hover:text-base-content/70' : ''}`}
          onClick={onLabelClick}
        >
          <span className="flex-1 text-center">{header}</span>
          <span className="text-xs font-normal text-base-content/35">{subHeader}</span>
        </span>
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">
        {children}
      </div>
    </div>
  )
}

// ── Day agenda column ─────────────────────────────────────────────────────────

function DayAgendaColumn({ week, day, onEditDay }: { week: Week; day: Day; onEditDay: (day: Day) => void }) {
  const d = new Date(day.date + 'T00:00:00')
  const subHeader = `${d.getMonth() + 1}/${d.getDate()}`
  const header = DAY_NAMES[day.day_of_week - 1]

  const agendaItems = day.agenda_items
  const slotRegistry = week.slot_registry

  const slots = day.slot_order
    .filter(name => slotRegistry[name] && day.insertions.find(ins => ins.name === name)?.tasks.length)
    .map(name => {
      const ins = day.insertions.find(i => i.name === name)!
      return { name, label: slotRegistry[name].label ?? name, tasks: ins.tasks }
    })

  return (
    <Column header={header} subHeader={subHeader} onLabelClick={() => onEditDay(day)}>
      <div>
        {agendaItems.length > 0 && (
          <div>
            <div className="font-libertinus text-sm leading-snug px-1 py-1 flex flex-wrap">
              {agendaItems.map((item, i) => (
                <span key={i} className="whitespace-nowrap">
                  {i > 0 && <span className="text-base-content/30 mx-1">·</span>}
                  <span className={item.bold ? 'font-semibold' : 'text-base-content/70'}>{item.text}</span>
                </span>
              ))}
            </div>
            <div className="border-b border-base-300 mx-1 mb-2" />
          </div>
        )}
        <div className="flex flex-col gap-3">
          {slots.map(slot => (
            <div key={slot.name}>
              <div className="font-libertinus-sans text-sm font-semibold text-base-content pl-0 pr-2 pt-1 pb-1">{slot.label}</div>
              <div className="flex flex-col gap-1">
                {slot.tasks.map((task: Task) => (
                  <TaskCard key={task.id} text={task.text ?? ''} important={task.important} readOnly />
                ))}
              </div>
            </div>
          ))}
        </div>
      </div>
    </Column>
  )
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function AgendaPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const qc = useQueryClient()
  const pushRef = useRef<PlannerPush | null>(null)
  const [editingDay, setEditingDay] = useState<Day | null>(null)

  useEffect(() => {
    if (!startDate) return
    const { push, leave } = joinPlannerChannel(startDate, (week) => qc.setQueryData(['weeks', startDate], week))
    pushRef.current = push
    return () => { leave(); pushRef.current = null }
  }, [startDate, qc])

  const { data: week, isLoading, isError } = useQuery({
    queryKey: ['weeks', startDate],
    queryFn: () => fetchWeek(startDate!),
    enabled: !!startDate,
    staleTime: 0,
  })

  const { data: allTags = [] } = useQuery({ queryKey: ['tags'], queryFn: fetchAllTags })

  return (
    <WeekLayout>
      <div className="flex h-full overflow-hidden gap-2 p-4">
        {isLoading && <div className="text-base-content/40 text-sm">Loading…</div>}
        {isError && <div className="text-error text-sm">Failed to load week.</div>}
        {week && week.days.map(day => (
          <DayAgendaColumn key={day.id} week={week} day={day} onEditDay={setEditingDay} />
        ))}
      </div>
      {editingDay && (() => (
          <DayTagsModal
            header={DAY_NAMES[editingDay.day_of_week - 1]}
            dow={editingDay.day_of_week}
            tags={editingDay.tags}
            offers={editingDay.day_offers ?? []}
            offerOptions={[...new Set(week.days.flatMap(d => d.day_offers ?? []))].sort()}
            allTags={allTags}
            onSave={(customTags, implicit, offers) => {
              pushRef.current?.('update_day_tags', { day_id: editingDay.id, tags: customTags })
              pushRef.current?.('update_day_offers', { day_id: editingDay.id, offers })
              setEditingDay(prev => prev ? { ...prev, tags: [...implicit, ...customTags], day_offers: offers } : null)
            }}
            onClose={() => setEditingDay(null)}
          />
      ))()}
    </WeekLayout>
  )
}
