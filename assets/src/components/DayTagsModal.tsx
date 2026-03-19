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

export function DayTagsModal({ header, dow, tags, offers, offerOptions, allTags, onSave, onClose }: {
  header: string
  dow: number
  tags: string[]
  offers: string[]
  offerOptions: string[]
  allTags: string[]
  onSave: (customTags: string[], implicit: string[], offers: string[]) => void
  onClose: () => void
}) {
  const implicit = IMPLICIT_DAY_TAGS[dow] ?? []
  const appliesTags = tags.filter(t => !implicit.includes(t))
  const appliesOptions = allTags.filter(t => !implicit.includes(t))
  const offersTags = offers.filter(o => !implicit.includes(o))
  const offersOptions = offerOptions.filter(o => !implicit.includes(o))

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center">
      <div className="absolute inset-0 bg-base-content/20" onMouseDown={onClose} />
      <div className="relative bg-base-100 rounded-2xl shadow-2xl border border-base-300 w-80 p-5 flex flex-col gap-2">
        <div className="font-libertinus-sans font-semibold text-base">{header}</div>
        <TagPicker
          label="Applies"
          implicit={implicit}
          values={appliesTags}
          options={appliesOptions}
          onChange={newApplies => onSave(newApplies, implicit, offers)}
        />
        <TagPicker
          label="Offers"
          implicit={implicit}
          values={offersTags}
          options={offersOptions}
          onChange={newOffers => onSave(appliesTags, implicit, [...implicit, ...newOffers])}
        />
      </div>
    </div>
  )
}
