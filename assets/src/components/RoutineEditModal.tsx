import { useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { deleteRoutine, updateRoutine, type RoutineRow } from "../api/template";
import { Modal, useConfirm, useDiscardConfirm } from "./Modal";

export function RoutineEditModal({
  routine,
  readOnly: initialReadOnly = false,
  onClose,
  onSaved,
  onDeleted,
}: {
  routine: RoutineRow;
  readOnly?: boolean;
  onClose: () => void;
  onSaved: (updated: RoutineRow) => void;
  onDeleted: (id: number) => void;
}) {
  const queryClient = useQueryClient();
  const [editYaml, setEditYaml] = useState(routine.yaml ?? "");
  const [readOnly, setReadOnly] = useState(initialReadOnly);
  const [saving, setSaving] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);
  const initialYaml = routine.yaml ?? "";

  const { confirm, modal: confirmModal } = useConfirm();
  const { prompt: promptDiscard, modal: discardModal } = useDiscardConfirm(onClose);

  const handleClose = () => {
    if (!readOnly && editYaml !== initialYaml) promptDiscard();
    else onClose();
  };

  const handleSave = async () => {
    setSaving(true);
    setSaveError(null);
    try {
      const updated = await updateRoutine(routine.id, editYaml);
      queryClient.setQueryData(
        ["template"],
        (old: { routines: RoutineRow[]; core_task: RoutineRow | null } | undefined) => {
          if (!old) return old;
          if (updated.id === old.core_task?.id) return { ...old, core_task: updated };
          return { ...old, routines: old.routines.map((r) => r.id === updated.id ? updated : r) };
        },
      );
      onSaved(updated);
      onClose();
    } catch (err) {
      setSaveError(err instanceof Error ? err.message : "Save failed");
    } finally {
      setSaving(false);
    }
  };

  const handleDelete = () => {
    confirm(async () => {
      await deleteRoutine(routine.id);
      queryClient.setQueryData(
        ["template"],
        (old: { routines: RoutineRow[]; core_task: RoutineRow | null } | undefined) =>
          old ? { ...old, routines: old.routines.filter((r) => r.id !== routine.id) } : old,
      );
      onDeleted(routine.id);
      onClose();
    });
  };

  return (
    <>
      <Modal header={routine.name} width="w-2xl max-w-2xl" onClose={handleClose}>
        <textarea
          className={`font-mono text-xs w-full rounded border border-base-300 p-2 resize-none focus:outline-none ${readOnly ? "bg-base-200/50 text-base-content/60 cursor-default focus:border-base-300" : "bg-base-200 focus:border-base-content/40"}`}
          rows={20}
          value={editYaml}
          onChange={readOnly ? undefined : (e) => setEditYaml(e.target.value)}
          readOnly={readOnly}
          spellCheck={false}
        />
        {saveError && (
          <div className="font-libertinus text-sm text-error bg-error/10 rounded px-2 py-1">
            {saveError}
          </div>
        )}
        {readOnly ? (
          <div className="flex justify-between gap-2">
            <button
              type="button"
              className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 hover:bg-base-200 transition-colors"
              onClick={() => setReadOnly(false)}
            >
              Edit
            </button>
            <button
              type="button"
              className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 hover:bg-base-200 transition-colors"
              onClick={onClose}
            >
              Close
            </button>
          </div>
        ) : (
          <div className="flex justify-between gap-2">
            <button
              type="button"
              className="font-libertinus-sans px-3 py-1 text-sm rounded border border-error/40 text-error hover:bg-error/10 transition-colors"
              onClick={handleDelete}
            >
              Delete
            </button>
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
                disabled={saving}
              >
                {saving ? "Saving…" : "Save"}
              </button>
            </div>
          </div>
        )}
      </Modal>
      {confirmModal}
      {discardModal}
    </>
  );
}
