import { useState, useEffect, useRef } from 'react'
import { useParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import { Eye, EyeOff, Tag } from 'lucide-react'
import { fetchWeek, fetchWeeks } from '../api/weeks'
import type { Week, SlotRegistryCfg } from '../types'
import {
  DndContext, DragOverlay, PointerSensor, useSensor, useSensors,
  pointerWithin, useDroppable, type DragStartEvent, type DragOverEvent, type DragEndEvent,
} from '@dnd-kit/core'
import { SortableContext, verticalListSortingStrategy, arrayMove } from '@dnd-kit/sortable'
import { TaskCard, SortableTaskItem, DropPlaceholder } from '../components/TaskDnd'
import WeekLayout from '../components/WeekLayout'

// ── Types ─────────────────────────────────────────────────────────────────────

type SlotItem = { id: string; text: string; important?: boolean; requires: string[]; prefers: string[] }
type Slot = { id: string; label: string; items: SlotItem[]; offers: string[] }
type AgendaItem = { text: string; bold: boolean }
type DayCol = { id: string; header: string; slots: Slot[]; tags: string[]; agendaItems: AgendaItem[] }

// ── Data ──────────────────────────────────────────────────────────────────────

const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

const INLAID_BOX = 'rounded-lg border border-base-300/70 bg-base-200/50 shadow-inner'
const INLAID_LABEL = 'font-libertinus-sans small-caps text-[10px] font-normal text-base-content/35 text-center leading-none px-2'

function sortedItems(tasks: { order_key: string; text: string; important?: boolean; requires?: string[]; prefers?: string[] }[], prefix: string): SlotItem[] {
  return [...tasks]
    .sort((a, b) => a.order_key.localeCompare(b.order_key))
    .map(t => ({ id: `${prefix}:${t.order_key}`, text: t.text, important: t.important, requires: t.requires ?? [], prefers: t.prefers ?? [] }))
}

// ── Slot matching ──────────────────────────────────────────────────────────────

function satisfies(offers: string[], needed: string[]) { return offers.includes('*') || needed.every(r => offers.includes(r)) }
function preferred(offers: string[], wanted: string[]) { return wanted.length > 0 && (offers.includes('*') || wanted.some(p => offers.includes(p))) }

function buildCols(week: Week, nextWeek: Week | undefined, slotRegistry: Record<string, SlotRegistryCfg>): DayCol[] {
  const inbox = week.week_slots.find(s => s.slot_type === 'inbox')
  const nextInbox = nextWeek?.week_slots.find(s => s.slot_type === 'inbox')

  const inboxCol: DayCol = {
    id: 'inbox', header: 'Inbox',
    slots: [{ id: 'inbox-slot', label: 'Inbox', items: sortedItems(inbox?.tasks ?? [], 'inbox'), offers: ['*'] }],
    tags: [], agendaItems: [],
  }

  const dayCols: DayCol[] = week.days.map(day => {
    const insertionsByName = Object.fromEntries(day.insertions.map(ins => [ins.name, ins]))
    const slots: Slot[] = day.slot_order
      .filter(name => slotRegistry[name])
      .map(name => ({
        id: `${name}:${day.id}`,
        label: slotRegistry[name].label ?? name,
        items: sortedItems(insertionsByName[name]?.tasks ?? [], `${name}:${day.id}`),
        offers: slotRegistry[name].offers ?? [],
      }))
    return { id: `day-${day.id}`, header: DAY_NAMES[day.day_of_week - 1], slots, tags: day.tags, agendaItems: day.agenda_items }
  })

  const nextCol: DayCol = {
    id: 'next-week', header: 'Next Week',
    slots: [{ id: 'next-slot', label: 'Next Week', items: sortedItems(nextInbox?.tasks ?? [], 'next'), offers: ['*'] }],
    tags: [], agendaItems: [],
  }

  return [inboxCol, ...dayCols, nextCol]
}


// ── Column shell ──────────────────────────────────────────────────────────────

function Column({ label, badge, children }: { label: string; badge?: ReactNode; children: ReactNode }) {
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

// ── Add task input ────────────────────────────────────────────────────────────

function AddTaskInput({ onAdd, onDone }: { onAdd: (text: string) => void; onDone: () => void }) {
  const [text, setText] = useState('')
  const ref = useRef<HTMLInputElement>(null)
  useEffect(() => { ref.current?.focus() }, [])

  const commit = () => {
    if (text.trim()) onAdd(text.trim())
    setText('')
    onDone()
  }

  return (
    <div className="font-libertinus text-base leading-tight px-2 py-1 rounded-lg border border-base-300 bg-base-100">
      <input
        ref={ref}
        value={text}
        onChange={e => setText(e.target.value)}
        onKeyDown={e => { if (e.key === 'Enter') commit(); if (e.key === 'Escape') { setText(''); onDone() } }}
        onBlur={commit}
        placeholder="New task…"
        className="w-full bg-transparent outline-none placeholder:text-base-content/30"
      />
    </div>
  )
}

// ── Slot section ──────────────────────────────────────────────────────────────

function DroppableSlot({ slot, phantom, isHighlighted, isDisabled, isDimmed, showEmpty, onAddTask }: {
  slot: Slot; phantom: SlotItem | null; isHighlighted: boolean; isDisabled: boolean; isDimmed: boolean; showEmpty: boolean; onAddTask: (slotId: string, text: string) => void
}) {
  const { setNodeRef } = useDroppable({ id: slot.id, disabled: isDisabled })
  const [adding, setAdding] = useState(false)
  const hasTasks = slot.items.length > 0
  const showFull = hasTasks || phantom != null
  const glowClass = isHighlighted ? 'ring-2 ring-blue-400 shadow-[0_0_10px_2px_rgba(96,165,250,0.45)]' : ''
  const dimClass = isDimmed ? 'opacity-30' : ''
  const add = (text: string) => onAddTask(slot.id, text)

  if (isDisabled) {
    return (
      <div ref={setNodeRef} className="invisible">
        <div className={`rounded-lg overflow-hidden ${showFull ? 'bg-base-100' : 'border border-base-300/70 bg-base-200/50 shadow-inner'}`}>
          <div className={showFull
            ? 'font-libertinus-sans text-sm font-semibold pl-0 pr-2 pt-1 pb-1'
            : 'font-libertinus-sans small-caps text-[10px] px-2 py-0.5'
          }>{slot.label}</div>
          {showFull && <div className="pb-4">{slot.items.map(item => (
            <div key={item.id} className="font-libertinus text-base leading-tight px-2 py-1">{item.text}</div>
          ))}</div>}
        </div>
      </div>
    )
  }

  return (
    <div
      ref={setNodeRef}
      className={`group rounded-lg overflow-hidden ${glowClass} ${dimClass} ${showFull ? 'bg-base-100' : adding ? 'bg-base-100 border border-base-300/70' : 'border border-base-300/70 hover:border-dashed bg-base-200/50 shadow-inner cursor-pointer'}`}
      onClick={!showFull && !adding ? () => setAdding(true) : undefined}
    >
      <div className={showFull
        ? 'font-libertinus-sans text-sm font-semibold text-base-content pl-0 pr-2 pt-1 pb-1'
        : 'font-libertinus-sans small-caps text-[10px] font-normal text-base-content/35 text-center px-2 py-0.5'
      }>
        {slot.label}
      </div>
      {showFull && (
        <SortableContext items={slot.items.map(i => i.id)} strategy={verticalListSortingStrategy}>
          <div className="flex flex-col gap-1 pb-4">
            {slot.items.map(item => (
              <SortableTaskItem key={item.id} id={item.id} text={item.text} important={item.important} />
            ))}
            {phantom && <DropPlaceholder text={phantom.text} />}
            {adding
              ? <AddTaskInput onAdd={add} onDone={() => setAdding(false)} />
              : showEmpty && <div onClick={() => setAdding(true)} className={`${INLAID_BOX} border-dashed ${INLAID_LABEL} py-px cursor-pointer select-none opacity-0 group-hover:opacity-100 transition-opacity hover:text-base-content/55`}>+</div>
            }
          </div>
        </SortableContext>
      )}
      {!showFull && adding && (
        <div className="px-2 pb-1">
          <AddTaskInput onAdd={add} onDone={() => setAdding(false)} />
        </div>
      )}
    </div>
  )
}

// ── Day column ────────────────────────────────────────────────────────────────

function DayColumn({ col, showEmpty, dragSourceSlotId, activeItem, openTagId, setOpenTagId, onAddTask }: {
  col: DayCol
  showEmpty: boolean
  dragSourceSlotId: string | null
  activeItem: SlotItem | null
  openTagId: string | null
  setOpenTagId: (id: string | null) => void
  onAddTask: (slotId: string, text: string) => void
}) {
  const reqTags = activeItem?.requires ?? []
  const prefTags = activeItem?.prefers ?? []
  const hasRequires = reqTags.length > 0

  const visibleSlots = col.slots.filter(s =>
    showEmpty || s.items.length > 0 || s.id === dragSourceSlotId
  )
  const showTags = openTagId === col.id
  const hasPopup = col.tags.length > 0 || col.agendaItems.length > 0
  const popupRef = useRef<HTMLSpanElement>(null)

  useEffect(() => {
    if (!showTags) return
    const handler = (e: MouseEvent) => {
      if (popupRef.current && !popupRef.current.contains(e.target as Node)) setOpenTagId(null)
    }
    document.addEventListener('mousedown', handler)
    return () => document.removeEventListener('mousedown', handler)
  }, [showTags, setOpenTagId])

  const tagToggle = hasPopup ? (
    <span className="relative inline-flex items-center" ref={popupRef}>
      <button
        onClick={() => setOpenTagId(showTags ? null : col.id)}
        className={`cursor-pointer rounded transition-colors ${showTags ? 'text-base-content/70' : 'text-base-content/25 hover:text-base-content/50'}`}
      >
        <Tag size={12} />
      </button>
      {showTags && (
        <div className="absolute -right-2 top-5 z-50 w-max max-w-48">
          <div className="bg-base-100 border border-base-300 rounded-2xl shadow-lg px-2.5 py-2 flex flex-col gap-2">
            {col.agendaItems.length > 0 && (
              <div>
                <div className="text-[10px] font-normal text-base-content/40 mb-1">agenda</div>
                <ul className="space-y-0">
                  {col.agendaItems.map((item, i) => (
                    <li key={i} className={`text-xs leading-tight${item.bold ? ' font-semibold' : ''}`}>{item.text}</li>
                  ))}
                </ul>
              </div>
            )}
            {col.tags.length > 0 && (
              <div>
                <div className="text-[10px] font-normal text-base-content/40 mb-1">tags</div>
                <div className="flex flex-wrap gap-1">
                  {col.tags.map(tag => (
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
    <Column label={col.header} badge={tagToggle}>
      <div>
        {visibleSlots.map((slot, i) => {
          const hasTasks = slot.items.length > 0
          const prevSlot = i > 0 ? visibleSlots[i - 1] : null
          const prevHasTasks = prevSlot ? prevSlot.items.length > 0 : false
          const mt = i === 0 ? '' : (hasTasks || prevHasTasks) ? 'mt-5' : 'mt-1'
          const phantom = activeItem && slot.id === dragSourceSlotId && !slot.items.some(i => i.id === activeItem.id)
            ? activeItem : null
          const isDisabled = activeItem !== null && hasRequires && !satisfies(slot.offers, reqTags) && slot.id !== dragSourceSlotId
          const hasConstraints = hasRequires || prefTags.length > 0
          const reqOk = !hasRequires || satisfies(slot.offers, reqTags)
          const prefOk = prefTags.length === 0 || preferred(slot.offers, prefTags)
          const isHighlighted = activeItem !== null && !isDisabled && hasConstraints && reqOk && prefOk
          const isDimmed = activeItem !== null && !isDisabled && !isHighlighted && slot.id !== dragSourceSlotId && hasConstraints
          return (
            <div key={slot.id} className={mt}>
              <DroppableSlot slot={slot} phantom={phantom} isHighlighted={isHighlighted} isDisabled={isDisabled} isDimmed={isDimmed} showEmpty={showEmpty} onAddTask={onAddTask} />
            </div>
          )
        })}
      </div>
    </Column>
  )
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function WeekColumnsPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const [cols, setCols] = useState<DayCol[]>([])
  const [activeItem, setActiveItem] = useState<SlotItem | null>(null)
  const [dragSourceSlotId, setDragSourceSlotId] = useState<string | null>(null)
  const [showEmpty, setShowEmpty] = useState(true)
  const [openTagId, setOpenTagId] = useState<string | null>(null)

  function addTask(slotId: string, text: string) {
    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(slot => {
        if (slot.id !== slotId) return slot
        const newItem: SlotItem = { id: `tmp-${Date.now()}-${Math.random()}`, text, requires: [], prefers: [] }
        return { ...slot, items: [...slot.items, newItem] }
      }),
    })))
  }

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

  useEffect(() => {
    if (!week) return
    setCols(buildCols(week, nextWeek, week.config.slot_registry ?? {}))
  }, [week, nextWeek])

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 5 } }))

  function findSlotForItem(itemId: string): { col: DayCol; slot: Slot } | null {
    for (const col of cols) {
      for (const slot of col.slots) {
        if (slot.items.some(it => it.id === itemId)) return { col, slot }
      }
    }
    return null
  }

  function findSlotById(slotId: string): { col: DayCol; slot: Slot } | null {
    for (const col of cols) {
      const slot = col.slots.find(s => s.id === slotId)
      if (slot) return { col, slot }
    }
    return null
  }

  function onDragStart({ active }: DragStartEvent) {
    const found = findSlotForItem(String(active.id))
    setActiveItem(found?.slot.items.find(it => it.id === String(active.id)) ?? null)
    setDragSourceSlotId(found?.slot.id ?? null)
  }

  function onDragOver({ active, over }: DragOverEvent) {
    if (!over) return
    const activeId = String(active.id)
    const overId = String(over.id)
    if (activeId === overId) return

    const src = findSlotForItem(activeId)
    if (!src) return

    // over is either a slot id or an item id
    const dstBySlot = findSlotById(overId)
    const dstByItem = findSlotForItem(overId)
    const dst = dstBySlot ?? dstByItem
    if (!dst || src.slot.id === dst.slot.id) return

    // Enforce requires constraint
    if (activeItem) {
      const req = activeItem.requires ?? []
      if (req.length > 0 && !satisfies(dst.slot.offers, req)) return
    }

    // Cross-slot move
    const item = src.slot.items.find(it => it.id === activeId)!
    const dstItemIdx = dst.slot.items.findIndex(it => it.id === overId)
    const insertAt = dstItemIdx === -1 ? dst.slot.items.length : dstItemIdx

    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(slot => {
        if (slot.id === src.slot.id) return { ...slot, items: slot.items.filter(it => it.id !== activeId) }
        if (slot.id === dst.slot.id) {
          const next = [...slot.items]
          next.splice(insertAt, 0, item)
          return { ...slot, items: next }
        }
        return slot
      }),
    })))
  }

  function onDragEnd({ active, over }: DragEndEvent) {
    const currentItem = activeItem
    setActiveItem(null)
    setDragSourceSlotId(null)
    if (!over) return
    const activeId = String(active.id)
    const overId = String(over.id)
    if (activeId === overId) return

    // Within-slot reorder only (cross-slot handled by onDragOver)
    const src = findSlotForItem(activeId)
    const dst = findSlotForItem(overId)
    if (!src || !dst || src.slot.id !== dst.slot.id) return

    // Enforce requires constraint (day columns only)
    if (currentItem) {
      const req = currentItem.requires ?? []
      if (req.length > 0 && !satisfies(dst.slot.offers, req)) return
    }

    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(slot => {
        if (slot.id !== src.slot.id) return slot
        const oldIdx = slot.items.findIndex(it => it.id === activeId)
        const newIdx = slot.items.findIndex(it => it.id === overId)
        return { ...slot, items: arrayMove(slot.items, oldIdx, newIdx) }
      }),
    })))
  }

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
    <DndContext sensors={sensors} collisionDetection={pointerWithin} onDragStart={onDragStart} onDragOver={onDragOver} onDragEnd={onDragEnd}>
      <WeekLayout actions={toggleEmpty}>
        <div className="flex h-full overflow-hidden gap-2 p-4">
          {isLoading && <div className="text-base-content/40 text-sm">Loading…</div>}
          {isError && <div className="text-error text-sm">Failed to load week.</div>}
          {cols.map(col => (
            <DayColumn key={col.id} col={col} showEmpty={showEmpty} dragSourceSlotId={dragSourceSlotId} activeItem={activeItem} openTagId={openTagId} setOpenTagId={setOpenTagId} onAddTask={addTask}  />
          ))}
        </div>
      </WeekLayout>
      <DragOverlay>
        {activeItem && <TaskCard text={activeItem.text} important={activeItem.important} ghost />}
      </DragOverlay>
    </DndContext>
  )
}
