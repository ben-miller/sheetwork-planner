import WeekLayout from '../components/WeekLayout'

const COLS = Array.from({ length: 9 }, (_, i) => ({
  header: `Col ${i + 1}`,
  items: Array.from({ length: 40 }, (_, j) => `Item ${j + 1}`),
}))

export default function WeekColumnsPage() {
  return (
    <WeekLayout>
      <div className="flex h-full overflow-hidden gap-2 p-4">
        {COLS.map(col => (
          <div key={col.header} className="flex flex-col flex-1 overflow-hidden border border-base-300 rounded-lg">
            <div className="shrink-0 px-3 py-2 border-b border-base-300 text-sm font-medium bg-base-200">
              {col.header}
            </div>
            <div className="flex-1 overflow-y-auto no-scrollbar p-2">
              {col.items.map(item => (
                <div key={item} className="text-xs py-0.5 text-base-content/60">{item}</div>
              ))}
            </div>
          </div>
        ))}
      </div>
    </WeekLayout>
  )
}
