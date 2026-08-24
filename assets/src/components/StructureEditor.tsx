import { useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { updateStructure, type TemplateData } from "../api/template";
import { useDiscardConfirm } from "./Modal";

// Whole-structure plain-text editor. Replaces the old drag-and-drop
// RoutineStructureList (Admin Settings) and TemplatePage's inline reorder
// UI — both reimplemented the same create/reorder logic independently
// against the same data. This is the one shared editing surface for both.
export function StructureEditor({
  structureYaml,
  onSaved,
  onRequestClose,
}: {
  structureYaml: string;
  onSaved?: (data: TemplateData) => void;
  onRequestClose?: () => void;
}) {
  const qc = useQueryClient();
  const [yaml, setYaml] = useState(structureYaml);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const dirty = yaml !== structureYaml;

  const handleSave = async () => {
    setSaving(true);
    setError(null);
    try {
      const data = await updateStructure(yaml);
      qc.setQueryData(["template"], data);
      onSaved?.(data);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Save failed");
    } finally {
      setSaving(false);
    }
  };

  const { prompt: promptDiscard, modal: discardModal } = useDiscardConfirm(() =>
    onRequestClose?.(),
  );

  const handleClose = () => {
    if (dirty) promptDiscard();
    else onRequestClose?.();
  };

  return (
    <div className="flex flex-col gap-2 h-full">
      <textarea
        className="font-mono text-xs w-full flex-1 rounded border border-base-300 bg-base-200 p-2 resize-none focus:outline-none focus:border-base-content/40"
        value={yaml}
        onChange={(e) => setYaml(e.target.value)}
        spellCheck={false}
      />
      {error && (
        <div className="font-libertinus text-sm text-error bg-error/10 rounded px-2 py-1 whitespace-pre-wrap">
          {error}
        </div>
      )}
      <div className="flex justify-end gap-2">
        {onRequestClose && (
          <button
            type="button"
            className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 hover:bg-base-200 transition-colors"
            onClick={handleClose}
          >
            Close
          </button>
        )}
        <button
          type="button"
          className="font-libertinus-sans px-3 py-1 text-sm rounded bg-base-content text-base-100 hover:opacity-80 transition-opacity disabled:opacity-40"
          onClick={handleSave}
          disabled={saving || !dirty}
        >
          {saving ? "Saving…" : "Save"}
        </button>
      </div>
      {discardModal}
    </div>
  );
}
