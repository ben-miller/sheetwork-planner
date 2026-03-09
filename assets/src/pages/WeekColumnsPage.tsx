import { useState, useEffect, useRef } from 'react'
import { useParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import { Eye, EyeOff, Tag, Plus } from 'lucide-react'
import { fetchWeek, fetchWeeks } from '../api/weeks'
import { joinPlannerChannel, dndDebug, type PlannerPush } from '../api/planner_channel'
import type { Week, SlotRegistryCfg } from '../types'
import {
  DndContext, DragOverlay, PointerSensor, useSensor, useSensors,
  pointerWithin, closestCenter, getFirstCollision, useDroppable,
  type DragStartEvent, type DragOverEvent, type DragEndEvent, type CollisionDetection,
} from '@dnd-kit/core'
import { SortableContext, verticalListSortingStrategy, arrayMove } from '@dnd-kit/sortable'
import { TaskCard, SortableTaskItem, DropPlaceholder } from '../components/TaskDnd'
import WeekLayout from '../components/WeekLayout'

// ── Types ─────────────────────────────────────────────────────────────────────

type SlotItem = { id: string; taskId: number; containerId: number; text: string; important?: boolean; tags: string[]; requires: string[]; prefers: string[] }
type Slot = { id: string; containerId: number; label: string; items: SlotItem[]; offers: string[] }
type AgendaItem = { text: string; bold: boolean }
type DayCol = { id: string; header: string; slots: Slot[]; tags: string[]; agendaItems: AgendaItem[] }

// ── Data ──────────────────────────────────────────────────────────────────────

const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

const INLAID_BOX = 'rounded-lg border border-base-300/70 bg-base-200/50 shadow-inner'
const INLAID_LABEL = 'font-libertinus-sans small-caps text-[10px] font-normal text-base-content/35 text-center leading-none px-2'

function sortedItems(tasks: { id: number; container_id: number; order_key: string; text: string | null; important?: boolean; tags?: string[]; requires?: string[]; prefers?: string[] }[], prefix: string): SlotItem[] {
  return [...tasks]
    .sort((a, b) => a.order_key.localeCompare(b.order_key))
    .map(t => ({ id: `${prefix}:${t.order_key}`, taskId: t.id, containerId: t.container_id, text: t.text ?? '', important: t.important, tags: t.tags ?? [], requires: t.requires ?? [], prefers: t.prefers ?? [] }))
}

// ── Slot matching ──────────────────────────────────────────────────────────────

function satisfies(offers: string[], needed: string[]) { return needed.length === 0 || offers.includes('*') || needed.some(r => offers.includes(r)) }
function preferred(offers: string[], wanted: string[]) { return wanted.length > 0 && (offers.includes('*') || wanted.some(p => offers.includes(p))) }

function buildCols(week: Week, nextWeek: Week | undefined, slotRegistry: Record<string, SlotRegistryCfg>): DayCol[] {
  const inbox = week.week_slots.find(s => s.slot_type === 'inbox')
  const nextInbox = nextWeek?.week_slots.find(s => s.slot_type === 'inbox')

  const inboxContainerId = inbox?.container_id ?? 0
  const inboxCol: DayCol = {
    id: 'inbox', header: 'Inbox',
    slots: [{ id: 'inbox-slot', containerId: inboxContainerId, label: 'Inbox', items: sortedItems(inbox?.tasks ?? [], 'inbox'), offers: ['*'] }],
    tags: [], agendaItems: [],
  }

  const dayCols: DayCol[] = week.days.map(day => {
    const insertionsByName = Object.fromEntries(day.insertions.map(ins => [ins.name, ins]))
    const slots: Slot[] = day.slot_order
      .filter(name => slotRegistry[name] && insertionsByName[name]?.container_id)
      .map(name => ({
        id: `${name}:${day.id}`,
        containerId: insertionsByName[name].container_id,
        label: slotRegistry[name].label ?? name,
        items: sortedItems(insertionsByName[name]?.tasks ?? [], `${name}:${day.id}`),
        offers: slotRegistry[name].offers ?? [],
      }))
    return { id: `day-${day.id}`, header: DAY_NAMES[day.day_of_week - 1], slots, tags: day.tags, agendaItems: day.agenda_items }
  })

  const nextContainerId = nextInbox?.container_id ?? 0
  const nextCol: DayCol = {
    id: 'next-week', header: 'Next Week',
    slots: nextContainerId ? [{ id: 'next-slot', containerId: nextContainerId, label: 'Next Week', items: sortedItems(nextInbox?.tasks ?? [], 'next'), offers: ['*'] }] : [],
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

// ── Task edit modal ───────────────────────────────────────────────────────────

function TagPicker({ label, values, options, onChange }: {
  label: string
  values: string[]
  options: string[]
  onChange: (v: string[]) => void
}) {
  const [open, setOpen] = useState(false)
  const [query, setQuery] = useState('')
  const containerRef = useRef<HTMLDivElement>(null)
  const inputRef = useRef<HTMLInputElement>(null)

  const allOptions = [...new Set([...options, ...values])]
  const filtered = allOptions.filter(o => o.toLowerCase().includes(query.toLowerCase()))
  const canAddCustom = query.trim() && !allOptions.map(o => o.toLowerCase()).includes(query.trim().toLowerCase())

  const toggle = (v: string) => onChange(values.includes(v) ? values.filter(x => x !== v) : [...values, v])
  const addCustom = () => {
    const v = query.trim()
    if (v && !values.includes(v)) onChange([...values, v])
    setQuery('')
  }

  useEffect(() => {
    if (open) inputRef.current?.focus()
  }, [open])

  useEffect(() => {
    const handler = (e: MouseEvent) => {
      if (containerRef.current && !containerRef.current.contains(e.target as Node)) {
        setOpen(false); setQuery('')
      }
    }
    document.addEventListener('mousedown', handler)
    return () => document.removeEventListener('mousedown', handler)
  }, [])

  return (
    <div ref={containerRef}>
      <div className="text-[10px] font-libertinus-sans small-caps font-normal text-base-content/40 mb-1.5">{label}</div>
      <div className="flex flex-wrap gap-1 items-center">
        {values.map(v => (
          <span key={v} className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-md bg-base-200 border border-base-300 text-xs font-libertinus-sans">
            {v}
            <button onMouseDown={e => { e.preventDefault(); toggle(v) }} className="text-base-content/40 hover:text-base-content ml-0.5 leading-none">×</button>
          </span>
        ))}
        <div className="relative">
          <button
            onMouseDown={e => { e.preventDefault(); setOpen(o => !o) }}
            className="w-5 h-5 rounded border border-base-300 text-base-content/40 hover:text-base-content hover:border-base-content/40 flex items-center justify-center transition-colors"
          ><Plus size={10} /></button>
          {open && (
            <div className="absolute top-full left-0 mt-1 w-48 bg-base-100 border border-base-300 rounded-lg shadow-xl z-20 overflow-hidden">
              <div className="px-2 py-1.5 border-b border-base-300">
                <input
                  ref={inputRef}
                  value={query}
                  onChange={e => setQuery(e.target.value)}
                  onKeyDown={e => {
                    if (e.key === 'Enter') { e.preventDefault(); canAddCustom ? addCustom() : filtered[0] && toggle(filtered[0]) }
                    if (e.key === 'Escape') { setOpen(false); setQuery('') }
                  }}
                  placeholder="Search…"
                  className="w-full text-xs font-libertinus-sans bg-transparent outline-none placeholder:text-base-content/25"
                />
              </div>
              <div className="max-h-44 overflow-y-auto">
                {filtered.map(opt => (
                  <div
                    key={opt}
                    onMouseDown={e => { e.preventDefault(); toggle(opt) }}
                    className="flex items-center gap-2 px-2.5 py-1.5 hover:bg-base-200 cursor-pointer"
                  >
                    <span className={`w-3.5 h-3.5 rounded border flex items-center justify-center shrink-0 text-[9px] transition-colors ${values.includes(opt) ? 'bg-base-content border-base-content text-base-100' : 'border-base-300'}`}>
                      {values.includes(opt) ? '✓' : ''}
                    </span>
                    <span className="text-xs font-libertinus-sans">{opt}</span>
                  </div>
                ))}
                {canAddCustom && (
                  <div
                    onMouseDown={e => { e.preventDefault(); addCustom() }}
                    className="flex items-center gap-2 px-2.5 py-1.5 hover:bg-base-200 cursor-pointer border-t border-base-300"
                  >
                    <span className="w-3.5 h-3.5 shrink-0" />
                    <span className="text-xs font-libertinus-sans text-base-content/50">Add "{query.trim()}"</span>
                  </div>
                )}
                {filtered.length === 0 && !canAddCustom && (
                  <div className="px-2.5 py-2 text-xs font-libertinus-sans text-base-content/30">No options</div>
                )}
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}

function TaskEditModal({ item, onSave, onClose, offerOptions, tagOptions }: {
  item: SlotItem
  onSave: (updated: SlotItem) => void
  onClose: () => void
  offerOptions: string[]
  tagOptions: string[]
}) {
  const [draft, setDraft] = useState(item)
  const textRef = useRef<HTMLTextAreaElement>(null)

  useEffect(() => { textRef.current?.focus(); textRef.current?.select() }, [])

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center">
      <div className="absolute inset-0 bg-base-content/20 backdrop-blur-sm" onMouseDown={() => { onSave(draft); onClose() }} />
      <div className="relative bg-base-100 rounded-2xl shadow-2xl border border-base-300 w-96 p-5 flex flex-col gap-4">
        <textarea
          ref={textRef}
          value={draft.text ?? ''}
          onChange={e => setDraft(d => ({ ...d, text: e.target.value }))}
          onKeyDown={e => { if (e.key === 'Escape') { onSave(draft); onClose() } }}
          className="font-libertinus text-lg leading-snug bg-transparent outline-none resize-none border-b border-base-300 focus:border-base-content/40 pb-0.5 w-full"
          rows={1}
        />
        <TagPicker label="Tags" values={draft.tags} options={tagOptions} onChange={v => setDraft(d => ({ ...d, tags: v }))} />
        <TagPicker label="Requires" values={draft.requires} options={offerOptions} onChange={v => setDraft(d => ({ ...d, requires: v }))} />
        <TagPicker label="Prefers" values={draft.prefers} options={offerOptions} onChange={v => setDraft(d => ({ ...d, prefers: v }))} />
        <div className="flex justify-end pt-1">
          <button onClick={() => { onSave(draft); onClose() }} className="px-3 py-1 rounded-lg bg-base-content text-base-100 text-sm font-libertinus-sans font-medium">Save</button>
        </div>
      </div>
    </div>
  )
}

// ── Add task input ────────────────────────────────────────────────────────────

function AddTaskInput({ onAdd, onDone, onEscape, initialValue }: {
  onAdd: (text: string) => void
  onDone: (remaining: string) => void
  onEscape: (draft: string) => void
  initialValue: string
}) {
  const [text, setText] = useState(initialValue)
  const ref = useRef<HTMLInputElement>(null)
  useEffect(() => { ref.current?.focus() }, [])

  return (
    <div className="font-libertinus text-base leading-tight px-2 py-1 rounded-lg border border-base-300 bg-base-100">
      <input
        ref={ref}
        value={text}
        onChange={e => setText(e.target.value)}
        onKeyDown={e => {
          if (e.key === 'Enter') { if (text.trim()) onAdd(text.trim()); setText('') }
          if (e.key === 'Escape') { onEscape(text); }
        }}
        onBlur={() => { if (text.trim()) onAdd(text.trim()); onDone('') }}
        placeholder="New task…"
        className="w-full bg-transparent outline-none placeholder:text-base-content/30"
      />
    </div>
  )
}

// ── Slot section ──────────────────────────────────────────────────────────────

function DroppableSlot({ slot, phantom, isHighlighted, isExcluded, showEmpty, onAddTask, onHoverItem, onEditItem }: {
  slot: Slot; phantom: SlotItem | null; isHighlighted: boolean; isExcluded: boolean; showEmpty: boolean
  onAddTask: (slotId: string, text: string) => void
  onHoverItem: (id: string | null) => void
  onEditItem: (item: SlotItem) => void
}) {
  const { setNodeRef } = useDroppable({ id: slot.id, disabled: isExcluded })
  registerSlotId(slot.id)
  const [adding, setAdding] = useState(false)
  const [draft, setDraft] = useState('')
  const hasTasks = slot.items.length > 0
  const showFull = hasTasks || phantom != null
  const glowClass = isHighlighted ? 'ring-2 ring-blue-400 shadow-[0_0_10px_2px_rgba(96,165,250,0.45)]' : ''
  const excludedClass = isExcluded ? 'opacity-20 pointer-events-none' : ''
  const add = (text: string) => onAddTask(slot.id, text)

  return (
    <div
      ref={setNodeRef}
      className={`group rounded-lg transition-colors ${glowClass} ${excludedClass} ${showFull ? 'bg-base-100' : adding ? 'bg-base-100 border border-base-300/70' : 'border border-base-300/70 hover:bg-base-300/60 bg-base-200/50 shadow-inner cursor-pointer'}`}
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
              <div key={item.id} onMouseEnter={() => onHoverItem(item.id)} onMouseLeave={() => onHoverItem(null)} onClick={() => onEditItem(item)}>
                <SortableTaskItem id={item.id} text={item.text} important={item.important} disabled={isExcluded} />
              </div>
            ))}
            {phantom && <DropPlaceholder text={phantom.text} />}
            {adding
              ? <AddTaskInput onAdd={add} onDone={(r) => { setDraft(r); setAdding(false) }} onEscape={(d) => { setDraft(d); setAdding(false) }} initialValue={draft} />
              : showEmpty && <div onClick={() => setAdding(true)} className={`${INLAID_BOX} border-dashed ${INLAID_LABEL} py-px cursor-pointer select-none opacity-0 group-hover:opacity-100 transition-opacity hover:bg-base-300/60 hover:text-base-content/70`}>+</div>
            }
          </div>
        </SortableContext>
      )}
      {!showFull && adding && (
        <div className="px-2 pb-1">
          <AddTaskInput onAdd={add} onDone={(r) => { setDraft(r); setAdding(false) }} onEscape={(d) => { setDraft(d); setAdding(false) }} initialValue={draft} />
        </div>
      )}
    </div>
  )
}

// ── Day column ────────────────────────────────────────────────────────────────

function DayColumn({ col, showEmpty, dragSourceSlotId, activeItem, openTagId, setOpenTagId, onAddTask, onHoverItem, onEditItem }: {
  col: DayCol
  showEmpty: boolean
  dragSourceSlotId: string | null
  activeItem: SlotItem | null
  openTagId: string | null
  setOpenTagId: (id: string | null) => void
  onAddTask: (slotId: string, text: string) => void
  onHoverItem: (id: string | null) => void
  onEditItem: (item: SlotItem) => void
}) {
  const reqTags = activeItem?.requires ?? []
  const prefTags = activeItem?.prefers ?? []
  const hasRequires = reqTags.length > 0
  const hasConstraints = hasRequires || prefTags.length > 0

  const visibleSlots = col.slots.filter(s => showEmpty || s.items.length > 0 || s.id === dragSourceSlotId)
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
          const phantom = activeItem && slot.id === dragSourceSlotId && !slot.items.some(it => it.id === activeItem.id)
            ? activeItem : null
          const hasTasks = slot.items.length > 0 || phantom != null
          const prevSlot = i > 0 ? visibleSlots[i - 1] : null
          const prevHasTasks = prevSlot ? prevSlot.items.length > 0 || prevSlot.id === dragSourceSlotId : false
          const mt = i === 0 ? '' : (hasTasks || prevHasTasks) ? 'mt-5' : 'mt-1'
          const reqOk = satisfies(slot.offers, reqTags)
          const prefOk = preferred(slot.offers, prefTags)
          const isHighlighted = activeItem !== null && hasConstraints && (
            hasRequires ? reqOk : prefOk
          )
          const isExcluded = activeItem !== null && reqTags.length > 0 && !reqOk && slot.id !== dragSourceSlotId
          return (
            <div key={slot.id} className={mt}>
              <DroppableSlot slot={slot} phantom={phantom} isHighlighted={isHighlighted} isExcluded={isExcluded} showEmpty={showEmpty} onAddTask={onAddTask} onHoverItem={onHoverItem} onEditItem={onEditItem} />
            </div>
          )
        })}
      </div>
    </Column>
  )
}

// ── Collision detection ───────────────────────────────────────────────────────
// Use pointerWithin to find the slot, then closestCenter within that slot for items.

const slotIds = new Set<string>()
function registerSlotId(id: string) { slotIds.add(id) }

const collisionDetection: CollisionDetection = (args) => {
  // First: find which slot droppable the pointer is within
  const slotMatches = pointerWithin(args).filter(({ id }) => slotIds.has(String(id)))
  if (slotMatches.length > 0) {
    const slotId = String(getFirstCollision(slotMatches, 'id'))
    // Within this slot, find the closest item
    const itemCandidates = args.droppableContainers.filter(
      c => !slotIds.has(String(c.id)) && pointerWithin({ ...args, droppableContainers: [c] }).length > 0
    )
    if (itemCandidates.length > 0) {
      return closestCenter({ ...args, droppableContainers: itemCandidates })
    }
    return [{ id: slotId }]
  }
  return pointerWithin(args)
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function WeekColumnsPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const [cols, _setCols] = useState<DayCol[]>([])
  const [activeItem, _setActiveItem] = useState<SlotItem | null>(null)
  const activeItemRef = useRef<SlotItem | null>(null)
  const setActiveItem = (item: SlotItem | null) => { activeItemRef.current = item; _setActiveItem(item) }

  const [dragSourceSlotId, _setDragSourceSlotId] = useState<string | null>(null)
  const dragSourceSlotIdRef = useRef<string | null>(null)
  const setDragSourceSlotId = (id: string | null) => { dragSourceSlotIdRef.current = id; _setDragSourceSlotId(id) }
  const [showEmpty, setShowEmpty] = useState(true)
  const [openTagId, setOpenTagId] = useState<string | null>(null)

  const [editingItem, setEditingItem] = useState<SlotItem | null>(null)
  const hoveredItemId = useRef<string | null>(null)
  const colsRef = useRef<DayCol[]>([])
  const pushRef = useRef<PlannerPush | null>(null)

  // Keep colsRef in sync so drag handlers always have current state
  const setCols = (updater: DayCol[] | ((prev: DayCol[]) => DayCol[])) => {
    _setCols(prev => {
      const next = typeof updater === 'function' ? updater(prev) : updater
      colsRef.current = next
      return next
    })
  }

  useEffect(() => {
    if (!startDate) return
    const { push, leave } = joinPlannerChannel(startDate)
    pushRef.current = push
    return () => { leave(); pushRef.current = null }
  }, [startDate])

  useEffect(() => {
    const handler = (e: KeyboardEvent) => {
      if (e.key === 'c' && hoveredItemId.current && !(e.target instanceof HTMLInputElement)) {
        deleteTask(hoveredItemId.current)
      }
    }
    window.addEventListener('keydown', handler)
    return () => window.removeEventListener('keydown', handler)
  }, [])

  function updateItem(updated: SlotItem) {
    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(slot => ({
        ...slot,
        items: slot.items.map(it => it.id === updated.id ? updated : it),
      })),
    })))
    pushRef.current?.('update_task', { task_id: updated.taskId, text: updated.text, tags: updated.tags, requires: updated.requires, prefers: updated.prefers })
  }

  function deleteTask(itemId: string) {
    const item = colsRef.current.flatMap(c => c.slots.flatMap(s => s.items)).find(it => it.id === itemId)
    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(slot => ({ ...slot, items: slot.items.filter(it => it.id !== itemId) })),
    })))
    if (item) pushRef.current?.('delete_task', { task_id: item.taskId })
  }

  function addTask(slotId: string, text: string) {
    const slot = colsRef.current.flatMap(c => c.slots).find(s => s.id === slotId)
    const containerId = slot?.containerId ?? 0
    // Optimistic update with a temporary id
    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(s => {
        if (s.id !== slotId) return s
        const newItem: SlotItem = { id: `tmp-${Date.now()}-${Math.random()}`, taskId: 0, containerId, text, tags: [], requires: [], prefers: [] }
        return { ...s, items: [...s.items, newItem] }
      }),
    })))
    if (containerId) pushRef.current?.('add_task', { container_id: containerId, text })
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

    const src = findSlotForItem(activeId)
    if (!src) return

    const dst = findSlotById(overId) ?? findSlotForItem(overId)
    if (!dst || src.slot.id === dst.slot.id) return
    if (activeItemRef.current && !satisfies(dst.slot.offers, activeItemRef.current.requires)) return

    const item = src.slot.items.find(it => it.id === activeId)!
    const overIndex = dst.slot.items.findIndex(it => it.id === overId)

    // Determine insert position using pointer position relative to over item
    const isBelowOverItem = over.rect && active.rect.current.translated &&
      active.rect.current.translated.top > over.rect.top + over.rect.height
    const newIndex = overIndex >= 0 ? overIndex + (isBelowOverItem ? 1 : 0) : dst.slot.items.length

    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(slot => {
        if (slot.id === src.slot.id) return { ...slot, items: slot.items.filter(it => it.id !== activeId) }
        if (slot.id === dst.slot.id) {
          const next = slot.items.filter(it => it.id !== activeId)
          next.splice(newIndex, 0, item)
          return { ...slot, items: next }
        }
        return slot
      }),
    })))
  }

  function onDragEnd({ active, over }: DragEndEvent) {
    const currentItem = activeItemRef.current
    const srcSlotId = dragSourceSlotIdRef.current
    setActiveItem(null)
    setDragSourceSlotId(null)

    const log = (msg: string) => { if (dndDebug()) pushRef.current?.('log', { msg }) }

    if (!currentItem) { log('no currentItem'); return }
    const activeId = String(active.id)
    const overId = over ? String(over.id) : null

    // Find where the item actually is now (colsRef is always current)
    let finalSlot: Slot | null = null
    let finalIdx = -1
    for (const col of colsRef.current) {
      for (const slot of col.slots) {
        const idx = slot.items.findIndex(it => it.id === activeId)
        if (idx !== -1) { finalSlot = slot; finalIdx = idx; break }
      }
      if (finalSlot) break
    }
    if (!finalSlot) { log(`item not found in colsRef: ${activeId}`); return }
    if (!finalSlot.containerId) { log(`no containerId: ${finalSlot.id}`); return }
    log(`finalSlot=${finalSlot.id} src=${srcSlotId} idx=${finalIdx} taskId=${currentItem.taskId}`)

    if (finalSlot.id !== srcSlotId) {
      // Cross-slot: onDragOver already positioned the item correctly in colsRef
      log(`cross-slot pos=${finalIdx + 1}`)
      pushRef.current?.('move_task', { task_id: currentItem.taskId, dst_container_id: finalSlot.containerId, position: finalIdx + 1 })
      return
    }

    // Within-slot reorder — only possible if over is non-null
    if (!over) { log('within-slot drop with no over, skipping'); return }
    if (!satisfies(finalSlot.offers, currentItem.requires)) return
    const overIdx = finalSlot.items.findIndex(it => it.id === overId)
    const endIdx = finalSlot.items.length - 1
    const newIdx = overIdx >= 0 ? overIdx : endIdx
    if (newIdx === finalIdx) return
    setCols(prev => prev.map(col => ({
      ...col,
      slots: col.slots.map(slot => {
        if (slot.id !== finalSlot!.id) return slot
        return { ...slot, items: arrayMove(slot.items, finalIdx, newIdx) }
      }),
    })))
    log(`within-slot pos=${newIdx + 1}`)
    pushRef.current?.('move_task', { task_id: currentItem.taskId, dst_container_id: finalSlot.containerId, position: newIdx + 1 })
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
    <DndContext sensors={sensors} collisionDetection={collisionDetection} onDragStart={onDragStart} onDragOver={onDragOver} onDragEnd={onDragEnd} onDragCancel={() => { setActiveItem(null); setDragSourceSlotId(null) }}>
      <WeekLayout actions={toggleEmpty}>
        <div className="flex h-full overflow-hidden gap-2 p-4">
          {isLoading && <div className="text-base-content/40 text-sm">Loading…</div>}
          {isError && <div className="text-error text-sm">Failed to load week.</div>}
          {cols.map(col => (
            <DayColumn key={col.id} col={col} showEmpty={showEmpty} dragSourceSlotId={dragSourceSlotId} activeItem={activeItem} openTagId={openTagId} setOpenTagId={setOpenTagId} onAddTask={addTask} onHoverItem={(id) => { hoveredItemId.current = id }} onEditItem={setEditingItem} />
          ))}
        </div>
      </WeekLayout>
      <DragOverlay>
        {activeItem && <TaskCard text={activeItem.text} important={activeItem.important} ghost />}
      </DragOverlay>
      {editingItem && (() => {
        const offerOptions = [...new Set(cols.flatMap(col => col.slots.flatMap(s => s.offers)).filter(o => o !== '*'))].sort()
        const tagOptions = [...new Set(cols.flatMap(col => col.slots.flatMap(s => s.items.flatMap(i => i.tags))))].sort()
        return (
          <TaskEditModal
            item={editingItem}
            onSave={updated => { updateItem(updated); setEditingItem(null) }}
            onClose={() => setEditingItem(null)}
            offerOptions={offerOptions}
            tagOptions={tagOptions}
          />
        )
      })()}
    </DndContext>
  )
}
