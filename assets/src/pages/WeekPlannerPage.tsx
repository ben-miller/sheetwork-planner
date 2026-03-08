import { useParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { useState, useRef, useEffect } from 'react'
import type { ReactNode } from 'react'
import { Tag, Eye, EyeOff } from 'lucide-react'
import {
  DndContext, DragOverlay, PointerSensor, useSensor, useSensors,
  closestCenter,
  type DragStartEvent, type DragEndEvent,
} from '@dnd-kit/core'
import { SortableContext, useSortable, verticalListSortingStrategy } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'
import { fetchWeek, fetchWeeks } from '../api/weeks'
import WeekLayout from '../components/WeekLayout'
import { TaskCard, DropPlaceholder, SortableTaskItem } from '../components/TaskDnd'
import type { Week, Day, SlotRegistryCfg, Task } from '../types'

// ── Helpers ───────────────────────────────────────────────────────────────────

function sorted<T extends { order_key: string }>(items: T[]): T[] {
  return [...items].sort((a, b) => a.order_key.localeCompare(b.order_key))
}

const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

// ── Shared column shell ───────────────────────────────────────────────────────

function Column({ label, badge, children }: {
  label: string
  badge?: ReactNode
  children: ReactNode
}) {
  return (
    <div className="relative flex flex-col border border-base-300 rounded-lg flex-1">
      <div className="flex items-center gap-2 px-3 py-2 border-b border-base-300 shrink-0">
        <span className="font-libertinus-sans font-bold text-base flex-1">{label}</span>
        {badge}
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">
        {children}
      </div>
    </div>
  )
}

// ── Task list ─────────────────────────────────────────────────────────────────

function TaskList({ tasks }: { tasks: Task[] }) {
  return (
    <SortableContext items={tasks.map(t => t.order_key)} strategy={verticalListSortingStrategy}>
      <div className="flex flex-col gap-1">
        {tasks.map((t, i) => <SortableTaskItem key={t.id ?? i} id={t.order_key} text={t.text} important={t.important} />)}
      </div>
    </SortableContext>
  )
}

// ── Inbox ─────────────────────────────────────────────────────────────────────

function InboxPanel({ week, label, isDragging }: { week: Week | undefined; label: string; isDragging: boolean }) {
  const inbox = week?.week_slots.find(s => s.slot_type === 'inbox')
  const tasks = inbox?.tasks ?? []

  const badge = tasks.length > 0
    ? <span className="badge badge-sm badge-warning">+{tasks.length}</span>
    : undefined

  return (
    <Column label={label} badge={badge}>
      {tasks.length > 0 && <TaskList tasks={tasks} />}
      {isDragging && <DropPlaceholder text="…" />}
    </Column>
  )
}

// ── Day column ────────────────────────────────────────────────────────────────

function DayColumn({ day, slotRegistry, openTagDay, setOpenTagDay, showEmpty, isDragging, activeTask }: {
  day: Day
  slotRegistry: Record<string, SlotRegistryCfg>
  openTagDay: number | null
  setOpenTagDay: (id: number | null) => void
  showEmpty: boolean
  isDragging: boolean
  activeTask: Task | null
}) {
  const insertionsByName = Object.fromEntries(day.insertions.map(ins => [ins.name, ins]))
  const availableSlots = day.slot_order
    .map(name => [name, slotRegistry[name]] as [string, SlotRegistryCfg])
    .filter(([name, cfg]) => cfg != null && (showEmpty || (insertionsByName[name]?.tasks?.length ?? 0) > 0))
  const empty = availableSlots.length === 0

  const showTags = openTagDay === day.id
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
    <span className="relative inline-flex items-center" ref={popupRef}>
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
                <div className="text-[10px] font-normal text-base-content/40 mb-1">agenda</div>
                <ul className="space-y-0">
                  {day.agenda_items.map((item, i) => (
                    <li key={i} className={`text-xs leading-tight${item.bold ? ' font-semibold' : ''}`}>{item.text}</li>
                  ))}
                </ul>
              </div>
            )}
            {day.tags.length > 0 && (
              <div>
                <div className="text-[10px] font-normal text-base-content/40 mb-1">tags</div>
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
    </span>
  ) : undefined

  return (
    <Column label={DAY_NAMES[day.day_of_week - 1]} badge={tagToggle}>
      {empty && !isDragging && <div className="text-sm text-base-content/25 italic text-center py-1">—</div>}

      <div>
        {availableSlots.map(([name, cfg], i) => {
          const ins = insertionsByName[name]
          const tasks: Task[] = ins?.tasks ?? []
          const isDropTarget = isDragging && tasks.length === 0
          const hasTasks = tasks.length > 0 || isDropTarget
          const prevName = i > 0 ? availableSlots[i - 1][0] : null
          const prevHasTasks = prevName ? (insertionsByName[prevName]?.tasks?.length ?? 0) > 0 : false
          const mt = i === 0 ? '' : (hasTasks || prevHasTasks) ? 'mt-5' : 'mt-1'
          return (
            <div
              key={name}
              className={`rounded-lg overflow-hidden ${mt} ${hasTasks ? 'bg-base-100' : 'border border-base-300/70 bg-base-200/50 shadow-inner'}`}
            >
              <div className={hasTasks
                ? 'font-libertinus-sans text-sm font-semibold text-base-content pl-0 pr-2 pt-1 pb-1'
                : 'font-libertinus-sans small-caps text-[10px] font-normal text-base-content/35 text-center px-2 py-0.5'
              }>
                {cfg.label ?? name}
              </div>
              {(tasks.length > 0 || isDropTarget) && (
                <div className="pb-1">
                  {tasks.length > 0 && <TaskList tasks={sorted(tasks)} />}
                  {isDragging && activeTask && <DropPlaceholder text={activeTask.text} />}
                </div>
              )}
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
  const [showEmpty, setShowEmpty] = useState(true)
  const [activeTask, setActiveTask] = useState<Task | null>(null)

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 5 } }))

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

  function findTask(id: string): Task | null {
    if (!week) return null
    for (const day of week.days) {
      for (const ins of day.insertions) {
        const t = ins.tasks.find(t => t.order_key === id)
        if (t) return t
      }
    }
    const inbox = week.week_slots.find(s => s.slot_type === 'inbox')
    return inbox?.tasks.find(t => t.order_key === id) ?? null
  }

  function onDragStart(e: DragStartEvent) {
    setActiveTask(findTask(String(e.active.id)))
  }

  function onDragEnd(_e: DragEndEvent) {
    setActiveTask(null)
  }

  const isDragging = activeTask !== null

  const toggleEmpty = (
    <button
      onClick={() => setShowEmpty(v => !v)}
      className={`cursor-pointer rounded p-1 transition-colors ${showEmpty ? 'text-base-content/25 hover:text-base-content/50' : 'text-base-content/70'}`}
      title={showEmpty ? 'Hide empty slots' : 'Show empty slots'}
    >
      {showEmpty ? <Eye size={14} /> : <EyeOff size={14} />}
    </button>
  )

  return (
    <DndContext sensors={sensors} collisionDetection={closestCenter} onDragStart={onDragStart} onDragEnd={onDragEnd}>
      <WeekLayout actions={toggleEmpty}>
        <div className="flex h-full overflow-hidden gap-2 p-4">
          {isLoading && <div className="text-base-content/40 text-sm">Loading…</div>}
          {isError && <div className="text-error text-sm">Failed to load week.</div>}
          {week && (
            <>
              <InboxPanel week={week} label="Inbox" isDragging={isDragging} />
              {week.days.map(day => (
                <DayColumn
                  key={day.id}
                  day={day}
                  slotRegistry={week.config.slot_registry ?? {}}
                  openTagDay={openTagDay}
                  setOpenTagDay={setOpenTagDay}
                  showEmpty={showEmpty}
                  isDragging={isDragging}
                  activeTask={activeTask}
                />
              ))}
              <InboxPanel week={nextWeek} label="Next week" isDragging={isDragging} />
            </>
          )}
        </div>
      </WeekLayout>
      <DragOverlay>
        {activeTask && <TaskCard text={activeTask.text} important={activeTask.important} ghost />}
      </DragOverlay>
    </DndContext>
  )
}
