import { type ReactNode } from 'react'
import { useSortable } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'

const hoverRing = 'hover:border-orange-400/70 hover:shadow-[0_0_0_2px_rgba(251,146,60,0.25)]'

export function DropPlaceholder({ text }: { text: string }) {
  return (
    <div className="font-libertinus text-base leading-tight px-2 py-1 rounded-lg border border-dashed border-base-300 bg-base-200/40 text-transparent select-none">
      {text}
    </div>
  )
}

export function TaskCard({ text, important, ghost, hideBorder, readOnly }: { text: string; important?: boolean; ghost?: boolean; hideBorder?: boolean; readOnly?: boolean }) {
  const borderClass = ghost
    ? 'border-base-300'
    : readOnly
      ? 'border-transparent'
      : hideBorder
        ? `border-transparent ${hoverRing}`
        : `border-base-300 ${hoverRing}`
  return (
    <div className={`font-libertinus text-base leading-tight flex items-baseline gap-1.5 px-2 py-1 rounded-lg border bg-base-100 select-none transition-colors ${readOnly ? '' : ghost ? 'shadow-xl opacity-90 cursor-pointer' : 'cursor-pointer'} ${borderClass}`}>
      <span className={important ? 'font-semibold' : ''}>{text}</span>
    </div>
  )
}

export function SortableTaskItem({ id, text, important, disabled, hideBorder }: { id: string; text: string; important?: boolean; disabled?: boolean; hideBorder?: boolean }) {
  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({ id, disabled })
  return (
    <div
      ref={setNodeRef}
      style={{ transform: CSS.Transform.toString(transform), transition }}
      {...attributes}
      {...listeners}
    >
      {isDragging ? <DropPlaceholder text={text} /> : <TaskCard text={text} important={important} hideBorder={hideBorder} />}
    </div>
  )
}

// ── Routine card (template tab) ────────────────────────────────────────────────

export function RoutineCard({ name, visible, draggable, onClick, children }: { name: string; visible: boolean; draggable: boolean; onClick?: () => void; children?: ReactNode }) {
  const borderClass = draggable ? `border-base-300 ${hoverRing} cursor-grab active:cursor-grabbing` : 'border-base-300'
  return (
    <div
      className={`rounded-lg border bg-base-100 select-none transition-colors mb-1 ${borderClass} ${visible ? '' : 'opacity-30'}`}
      onClick={onClick}
    >
      <div className="px-2 py-1">
        <span className="font-libertinus-sans font-bold text-sm leading-tight">{name}</span>
      </div>
      {children}
    </div>
  )
}

export function SortableRoutineCard({ id, name, visible, onClick, children }: { id: number; name: string; visible: boolean; onClick?: () => void; children?: ReactNode }) {
  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({ id })
  return (
    <div
      ref={setNodeRef}
      style={{ transform: CSS.Transform.toString(transform), transition, opacity: isDragging ? 0.3 : 1 }}
      {...attributes}
      {...listeners}
    >
      <RoutineCard name={name} visible={visible} draggable onClick={onClick}>{children}</RoutineCard>
    </div>
  )
}
