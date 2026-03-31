import { useState } from "react";
import { IMPLICIT_DAY_TAGS } from "../lib/buildCols";
import { Modal, useDiscardConfirm } from "./Modal";
import { TagPicker } from "./TagPicker";

export function DayTagsModal({
  header,
  dow,
  tags,
  offers,
  offerOptions,
  allTags,
  onSave,
  onClose,
}: {
  header: string;
  dow: number;
  tags: string[];
  offers: string[];
  offerOptions: string[];
  allTags: string[];
  onSave: (customTags: string[], implicit: string[], offers: string[]) => void;
  onClose: () => void;
}) {
  const implicit = IMPLICIT_DAY_TAGS[dow] ?? [];
  const initialApplies = tags.filter((t) => !implicit.includes(t));
  const initialOffers = offers.filter((o) => !implicit.includes(o));

  const [draftApplies, setDraftApplies] = useState(initialApplies);
  const [draftOffers, setDraftOffers] = useState(initialOffers);
  const isDirty =
    JSON.stringify([...draftApplies].sort()) !==
      JSON.stringify([...initialApplies].sort()) ||
    JSON.stringify([...draftOffers].sort()) !==
      JSON.stringify([...initialOffers].sort());

  const { prompt: promptDiscard, modal: discardModal } =
    useDiscardConfirm(onClose);
  const handleClose = () => {
    if (isDirty) promptDiscard();
    else onClose();
  };

  const handleSave = () => {
    onSave(draftApplies, implicit, [...implicit, ...draftOffers]);
    onClose();
  };

  return (
    <>
      <Modal header={header} onClose={handleClose}>
        <TagPicker
          label="Applies"
          implicit={implicit}
          values={draftApplies}
          options={allTags.filter((t) => !implicit.includes(t))}
          onChange={setDraftApplies}
        />
        <TagPicker
          label="Offers"
          implicit={implicit}
          values={draftOffers}
          options={offerOptions.filter((o) => !implicit.includes(o))}
          onChange={setDraftOffers}
        />
        <div className="flex justify-end gap-2 pt-1">
          <button
            type="button"
            className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 hover:bg-base-200 transition-colors"
            onClick={handleClose}
          >
            Cancel
          </button>
          <button
            type="button"
            className="font-libertinus-sans px-3 py-1 text-sm rounded bg-base-content text-base-100 hover:opacity-80 transition-opacity disabled:opacity-40"
            onClick={handleSave}
            disabled={!isDirty}
          >
            Save
          </button>
        </div>
      </Modal>
      {discardModal}
    </>
  );
}
