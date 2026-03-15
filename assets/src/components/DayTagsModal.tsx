import { TagPicker } from './TagPicker'

export const IMPLICIT_DAY_TAGS: Record<number, string[]> = {
  1: ['mon', 'weekday'],
  2: ['tue', 'weekday'],
  3: ['wed', 'weekday'],
  4: ['thu', 'weekday'],
  5: ['fri', 'weekday'],
  6: ['sat', 'weekend'],
  7: ['sun', 'weekend'],
}

export function DayTagsModal({ header, dow, tags, allTags, onSave, onClose }: {
  header: string
  dow: number
  tags: string[]
  allTags: string[]
  onSave: (customTags: string[], implicit: string[]) => void
  onClose: () => void
}) {
  const implicit = IMPLICIT_DAY_TAGS[dow] ?? []
  const custom = tags.filter(t => !implicit.includes(t))
  const customOptions = allTags.filter(t => !implicit.includes(t))

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center">
      <div className="absolute inset-0 bg-base-content/20" onMouseDown={onClose} />
      <div className="relative bg-base-100 rounded-2xl shadow-2xl border border-base-300 w-80 p-5 flex flex-col gap-2">
        <div className="font-libertinus-sans font-semibold text-base">{header}</div>
        {implicit.length > 0 && (
          <div className="flex flex-wrap gap-1">
            {implicit.map(t => (
              <span key={t} className="inline-flex items-center px-1.5 py-0.5 rounded-md border text-xs font-libertinus-sans bg-base-200 border-base-300 text-base-content/30">{t}</span>
            ))}
          </div>
        )}
        <TagPicker
          label="Tags"
          values={custom}
          options={customOptions}
          onChange={tags => onSave(tags, implicit)}
        />
      </div>
    </div>
  )
}
