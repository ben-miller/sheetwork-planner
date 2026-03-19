import { Modal } from './Modal'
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
    <Modal header={header} onClose={onClose}>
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
    </Modal>
  )
}
