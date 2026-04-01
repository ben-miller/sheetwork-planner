import { useState } from "react";
import { Modal, useDiscardConfirm } from "./Modal";
import { TagPicker } from "./TagPicker";

export function DayTagsModal({
  header,
  tags,
  allTags,
  implicit = [],
  dayTags,
  dayTagOptions,
  onSave,
  onClose,
}: {
  header: string;
  tags: string[];
  allTags: string[];
  implicit?: string[];
  dayTags: string[];
  dayTagOptions: string[];
  onSave: (contextTags: string[], dayTags: string[]) => void;
  onClose: () => void;
}) {
  const [draftApplies, setDraftApplies] = useState(tags);
  const [draftDayTags, setDraftDayTags] = useState(dayTags);

  const isDirty =
    JSON.stringify([...draftApplies].sort()) !==
      JSON.stringify([...tags].sort()) ||
    JSON.stringify([...draftDayTags].sort()) !==
      JSON.stringify([...dayTags].sort());

  const { prompt: promptDiscard, modal: discardModal } =
    useDiscardConfirm(onClose);
  const handleClose = () => {
    if (isDirty) promptDiscard();
    else onClose();
  };

  const handleSave = () => {
    onSave(draftApplies, draftDayTags);
    onClose();
  };

  return (
    <>
      <Modal header={header} onClose={handleClose}>
        <TagPicker
          label="Applies"
          implicit={implicit}
          values={draftApplies}
          options={allTags}
          onChange={setDraftApplies}
        />
        {dayTagOptions.length > 0 && (
          <TagPicker
            label="Day Tags"
            implicit={[]}
            values={draftDayTags}
            options={dayTagOptions}
            onChange={setDraftDayTags}
          />
        )}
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
