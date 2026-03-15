import { useSortable } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'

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
        ? 'border-transparent hover:border-orange-400/70 hover:shadow-[0_0_0_2px_rgba(251,146,60,0.25)]'
        : 'border-base-300 hover:border-orange-400/70 hover:shadow-[0_0_0_2px_rgba(251,146,60,0.25)]'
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
