import { useState } from 'react'
import type { ReactNode } from 'react'
import { Eye, EyeOff } from 'lucide-react'
import {
  DndContext, DragOverlay, PointerSensor, useSensor, useSensors,
  closestCorners, useDroppable, type DragStartEvent, type DragOverEvent, type DragEndEvent,
} from '@dnd-kit/core'
import { SortableContext, verticalListSortingStrategy, arrayMove } from '@dnd-kit/sortable'
import { TaskCard, SortableTaskItem } from '../components/TaskDnd'
import WeekLayout from '../components/WeekLayout'

// ── Types ─────────────────────────────────────────────────────────────────────

type SlotItem = { id: string; text: string; important?: boolean }
type Slot = { id: string; label: string; items: SlotItem[] }
type DayCol = { id: string; header: string; slots: Slot[] }

// ── Data ──────────────────────────────────────────────────────────────────────

function mkItems(prefix: string, texts: string[]): SlotItem[] {
  return texts.map((text, i) => ({ id: `${prefix}-${i}`, text }))
}

const INITIAL_COLS: DayCol[] = [
  {
    id: 'inbox', header: 'Inbox',
    slots: [
      { id: 'inbox-main', label: 'Inbox', items: mkItems('inbox', ['Reply to Keiko re: Sunday', 'Book Shinkansen', 'Look into Eizo monitor', 'Set up automatic rent transfer', 'Order fountain pen ink', 'Check in with Yuki', 'Gym', 'Edit essay draft', 'Read Mishima ch. 12–14', 'Kyoto — Arashiyama', 'Shinkansen back', 'Unpack, laundry']) },
    ],
  },
  {
    id: 'mon', header: 'Monday',
    slots: [
      { id: 'mon-morning', label: 'Morning Tasks', items: mkItems('mon-m', ['Morning run', 'Anki — N2 vocab']) },
      { id: 'mon-kichijoji', label: 'Kichijoji AM', items: mkItems('mon-k', ['Coffee at Hattifnatt', 'Browse Book Off']) },
      { id: 'mon-errands', label: 'Errands', items: mkItems('mon-e', ['Grocery run', 'Call dentist']) },
      { id: 'mon-eve', label: 'Evening', items: [] },
    ],
  },
  {
    id: 'tue', header: 'Tuesday',
    slots: [
      { id: 'tue-morning', label: 'Morning Tasks', items: mkItems('tue-m', ['Gym']) },
      { id: 'tue-shibuya', label: 'Shibuya PM', items: mkItems('tue-s', ['Send invoice to client', 'Pick up package at Yamato']) },
      { id: 'tue-errands', label: 'Errands', items: [] },
      { id: 'tue-eve', label: 'Evening', items: mkItems('tue-e', ['Jazz class']) },
    ],
  },
  {
    id: 'wed', header: 'Wednesday',
    slots: [
      { id: 'wed-morning', label: 'Morning Tasks', items: mkItems('wed-m', ['Morning run', 'Budget spreadsheet']) },
      { id: 'wed-kichijoji', label: 'Kichijoji AM', items: [] },
      { id: 'wed-errands', label: 'Errands', items: mkItems('wed-e', ['Dry cleaning', 'Buy printer ink']) },
      { id: 'wed-eve', label: 'Evening', items: mkItems('wed-ev', ['Watch Tarkovsky: Mirror']) },
    ],
  },
  {
    id: 'thu', header: 'Thursday',
    slots: [
      { id: 'thu-morning', label: 'Morning Tasks', items: [] },
      { id: 'thu-shibuya', label: 'Shibuya PM', items: [] },
      { id: 'thu-errands', label: 'Errands', items: [] },
      { id: 'thu-eve', label: 'Evening', items: [] },
    ],
  },
  {
    id: 'fri', header: 'Friday',
    slots: [
      { id: 'fri-morning', label: 'Morning Tasks', items: mkItems('fri-m', ['Morning run']) },
      { id: 'fri-kichijoji', label: 'Kichijoji AM', items: mkItems('fri-k', ['Plan Kyoto itinerary', 'Buy train snacks']) },
      { id: 'fri-errands', label: 'Errands', items: mkItems('fri-e', ['Clean apartment']) },
      { id: 'fri-eve', label: 'Evening', items: mkItems('fri-ev', ['Jazz class']) },
    ],
  },
  {
    id: 'sat', header: 'Saturday',
    slots: [
      { id: 'sat-morning', label: 'Morning Tasks', items: mkItems('sat-m', ['Kyoto — Fushimi Inari', 'Nishiki market']) },
      { id: 'sat-eve', label: 'Evening', items: mkItems('sat-e', ['Dinner at Kikunoi']) },
    ],
  },
  {
    id: 'sun', header: 'Sunday',
    slots: [
      { id: 'sun-morning', label: 'Morning Tasks', items: [] },
      { id: 'sun-eve', label: 'Evening', items: [] },
    ],
  },
  {
    id: 'next', header: 'Next week',
    slots: [
      { id: 'next-main', label: 'Next week', items: mkItems('next', ['Renew gym membership', 'Tax return prep', 'Set up home NAS', 'Book Naoshima trip']) },
    ],
  },
]

// ── Column shell ──────────────────────────────────────────────────────────────

function Column({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="relative flex flex-col border border-base-300 rounded-lg flex-1">
      <div className="flex items-center gap-2 px-3 py-2 border-b border-base-300 shrink-0">
        <span className="font-libertinus-sans font-bold text-base flex-1">{label}</span>
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">
        {children}
      </div>
    </div>
  )
}

// ── Slot section ──────────────────────────────────────────────────────────────

function DroppableSlot({ slot }: { slot: Slot }) {
  const { setNodeRef } = useDroppable({ id: slot.id })
  const hasTasks = slot.items.length > 0
  return (
    <div className={`rounded-lg overflow-hidden ${hasTasks ? 'bg-base-100' : 'border border-base-300/70 bg-base-200/50 shadow-inner'}`}>
      <div className={hasTasks
        ? 'font-libertinus-sans text-sm font-semibold text-base-content pl-0 pr-2 pt-1 pb-1'
        : 'font-libertinus-sans small-caps text-xs font-semibold text-base-content/55 text-center px-2 py-0.5'
      }>
        {slot.label}
      </div>
      {hasTasks && (
        <SortableContext items={slot.items.map(i => i.id)} strategy={verticalListSortingStrategy}>
          <div ref={setNodeRef} className="flex flex-col gap-1 pb-1">
            {slot.items.map(item => (
              <SortableTaskItem key={item.id} id={item.id} text={item.text} important={item.important} />
            ))}
          </div>
        </SortableContext>
      )}
      {!hasTasks && <div ref={setNodeRef} />}
    </div>
  )
}

// ── Day column ────────────────────────────────────────────────────────────────

function DayColumn({ col, showEmpty }: { col: DayCol; showEmpty: boolean }) {
  const visibleSlots = showEmpty ? col.slots : col.slots.filter(s => s.items.length > 0)
  return (
    <Column label={col.header}>
      <div>
        {visibleSlots.map((slot, i) => {
          const hasTasks = slot.items.length > 0
          const prevSlot = i > 0 ? visibleSlots[i - 1] : null
          const prevHasTasks = prevSlot ? prevSlot.items.length > 0 : false
          const mt = i === 0 ? '' : (hasTasks || prevHasTasks) ? 'mt-5' : 'mt-1'
          return (
            <div key={slot.id} className={mt}>
              <DroppableSlot slot={slot} />
            </div>
          )
        })}
      </div>
    </Column>
  )
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function WeekColumnsPage() {
  const [cols, setCols] = useState(INITIAL_COLS)
  const [activeItem, setActiveItem] = useState<SlotItem | null>(null)
  const [showEmpty, setShowEmpty] = useState(true)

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
    setActiveItem(null)
    if (!over) return
    const activeId = String(active.id)
    const overId = String(over.id)
    if (activeId === overId) return

    // Within-slot reorder only (cross-slot handled by onDragOver)
    const src = findSlotForItem(activeId)
    const dst = findSlotForItem(overId)
    if (!src || !dst || src.slot.id !== dst.slot.id) return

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
    <DndContext sensors={sensors} collisionDetection={closestCorners} onDragStart={onDragStart} onDragOver={onDragOver} onDragEnd={onDragEnd}>
      <WeekLayout actions={toggleEmpty}>
        <div className="flex h-full overflow-hidden gap-2 p-4">
          {cols.map(col => (
            <DayColumn key={col.id} col={col} showEmpty={showEmpty} />
          ))}
        </div>
      </WeekLayout>
      <DragOverlay>
        {activeItem && <TaskCard text={activeItem.text} important={activeItem.important} ghost />}
      </DragOverlay>
    </DndContext>
  )
}
