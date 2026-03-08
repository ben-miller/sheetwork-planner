import { useSortable } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'

export function DropPlaceholder({ text }: { text: string }) {
  return (
    <div className="font-libertinus text-base leading-tight px-2 py-1 rounded-lg border border-dashed border-base-300 bg-base-200/40 text-transparent select-none">
      {text}
    </div>
  )
}

export function TaskCard({ text, important, ghost }: { text: string; important?: boolean; ghost?: boolean }) {
  return (
    <div className={`font-libertinus text-base leading-tight flex items-baseline gap-1.5 px-2 py-1 rounded-lg border border-base-300 bg-base-100 select-none transition-colors ${ghost ? 'shadow-xl opacity-90 cursor-grabbing' : 'hover:bg-base-200 cursor-grab'}`}>
      <span className={important ? 'font-semibold' : ''}>{text}</span>
    </div>
  )
}

export function SortableTaskItem({ id, text, important, disabled }: { id: string; text: string; important?: boolean; disabled?: boolean }) {
  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({ id, disabled })
  return (
    <div
      ref={setNodeRef}
      style={{ transform: CSS.Transform.toString(transform), transition }}
      {...attributes}
      {...listeners}
    >
      {isDragging ? <DropPlaceholder text={text} /> : <TaskCard text={text} important={important} />}
    </div>
  )
}
