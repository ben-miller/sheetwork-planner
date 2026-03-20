import type { ReactNode } from 'react'

export function useDayStatus(dateStr: string | undefined) {
  const today = new Date().toLocaleDateString('en-CA')
  return {
    isPast: !!dateStr && dateStr < today,
    isToday: dateStr === today,
  }
}

export function WeekDayColumn({
  header,
  subHeader,
  date,
  onLabelClick,
  children,
}: {
  header: string
  subHeader?: string
  date?: string
  onLabelClick?: () => void
  children: ReactNode
}) {
  const { isPast, isToday } = useDayStatus(date)

  return (
    <div
      className={`group relative flex flex-col border rounded-lg flex-1 min-w-0
        ${isToday ? 'border-base-content/40' : 'border-base-300'}
        ${isPast ? 'opacity-40' : ''}`}
    >
      <div
        className={`flex items-center gap-2 px-3 py-2 border-b shrink-0
          ${isToday ? 'border-base-content/40' : 'border-base-300'}`}
      >
        <span
          className={`font-libertinus-sans font-bold text-base flex-1 flex items-baseline
            ${onLabelClick && !isPast ? 'cursor-pointer hover:text-base-content/70' : ''}`}
          onClick={isPast ? undefined : onLabelClick}
        >
          <span className="flex-1 text-center">{header}</span>
          {subHeader && (
            <span className="text-xs font-normal text-base-content/35">{subHeader}</span>
          )}
        </span>
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">{children}</div>
    </div>
  )
}
