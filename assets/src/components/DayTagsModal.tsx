import { useState } from "react";
import { Modal, useDiscardConfirm } from "./Modal";
import { TagPicker } from "./TagPicker";

type Layout = "pinned" | "crammed" | null;

export function DayTagsModal({
  header,
  tags,
  allTags,
  implicit = [],
  errorTags = [],
  layout,
  tagsCustomized = false,
  onSave,
  onReset,
  onClose,
}: {
  header: string;
  tags: string[];
  allTags: string[];
  implicit?: string[];
  errorTags?: string[];
  layout: Layout;
  tagsCustomized?: boolean;
  onSave: (contextTags: string[], layout: Layout) => void;
  onReset?: () => void;
  onClose: () => void;
}) {
  const [draftApplies, setDraftApplies] = useState(tags);
  const [draftLayout, setDraftLayout] = useState<Layout>(layout);

  const isDirty =
    JSON.stringify([...draftApplies].sort()) !== JSON.stringify([...tags].sort()) ||
    draftLayout !== layout;

  const { prompt: promptDiscard, modal: discardModal } =
    useDiscardConfirm(onClose);
  const handleClose = () => {
    if (isDirty) promptDiscard();
    else onClose();
  };

  const handleSave = () => {
    onSave(draftApplies, draftLayout);
    onClose();
  };

  return (
    <>
      <Modal header={header} onClose={handleClose}>
        <TagPicker
          label="Applies"
          implicit={implicit}
          errorTags={errorTags}
          values={draftApplies}
          options={allTags}
          onChange={setDraftApplies}
        />
        <div>
          <div className="text-[10px] font-libertinus-sans small-caps font-normal text-base-content/40 mb-1.5">
            Layout
          </div>
          <select
            value={draftLayout ?? ""}
            onChange={(e) => setDraftLayout((e.target.value || null) as Layout)}
            className="border border-base-300 rounded px-2 py-0.5 text-sm bg-base-100 outline-none focus:border-base-content/40 font-libertinus-sans"
          >
            <option value="pinned">Pinned</option>
            <option value="crammed">Crammed</option>
            <option value="">Flow</option>
          </select>
        </div>
        <div className="flex justify-between items-center pt-1">
          <div>
            {tagsCustomized && onReset && (
              <button
                type="button"
                className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 text-base-content/50 hover:text-base-content hover:bg-base-200 transition-colors"
                onClick={() => { onReset(); }}
              >
                Reset to defaults
              </button>
            )}
          </div>
          <div className="flex gap-2">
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
        </div>
      </Modal>
      {discardModal}
    </>
  );
}
