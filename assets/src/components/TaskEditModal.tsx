import { useEffect, useRef, useState } from "react";
import { evaluateRequires } from "../lib/requiresExpr";
import type { SlotItem } from "../lib/buildCols";
import { Modal, useDiscardConfirm } from "./Modal";
import { TagPicker } from "./TagPicker";

// ── Requires input with tag autocomplete ──────────────────────────────────────

const KEYWORDS = new Set(["and", "or", "not"]);

function tokenAtCursor(value: string, cursor: number) {
  let start = cursor;
  while (start > 0 && /[a-z0-9-]/i.test(value[start - 1])) start--;
  let end = cursor;
  while (end < value.length && /[a-z0-9-]/i.test(value[end])) end++;
  const token = value.slice(start, end);
  if (!token || KEYWORDS.has(token.toLowerCase())) return null;
  return { token, start, end };
}

function RequiresInput({
  value,
  options,
  error,
  onChange,
}: {
  value: string | null;
  options: string[];
  error: string | null;
  onChange: (v: string | null) => void;
}) {
  const ref = useRef<HTMLInputElement>(null);
  const [cursor, setCursor] = useState(0);
  const [activeIdx, setActiveIdx] = useState(0);
  const [open, setOpen] = useState(false);
  const [showAll, setShowAll] = useState(false);

  const info = tokenAtCursor(value ?? "", cursor);
  const suggestions =
    showAll && !info
      ? options
      : info
        ? options.filter(
            (o) =>
              o.toLowerCase().startsWith(info.token.toLowerCase()) &&
              o.toLowerCase() !== info.token.toLowerCase(),
          )
        : [];

  const isOpen = open && suggestions.length > 0;

  const commit = (tag: string) => {
    setOpen(false);
    setShowAll(false);
    setActiveIdx(0);
    const v = value ?? "";
    const start = info?.start ?? cursor;
    const end = info?.end ?? cursor;
    const needsSpace = start > 0 && v[start - 1] !== " ";
    const next =
      v.slice(0, start) + (needsSpace ? " " : "") + tag + v.slice(end);
    onChange(next || null);
    setTimeout(() => {
      const pos = start + (needsSpace ? 1 : 0) + tag.length;
      ref.current?.setSelectionRange(pos, pos);
      ref.current?.focus();
    }, 0);
  };

  return (
    <div className="relative">
      {isOpen && (
        <button
          type="button"
          aria-label="Close suggestions"
          className="fixed inset-0 z-10"
          onMouseDown={() => {
            setOpen(false);
            setShowAll(false);
          }}
          onKeyDown={(e) => {
            if (e.key === "Enter" || e.key === " ") {
              setOpen(false);
              setShowAll(false);
            }
          }}
        />
      )}
      <input
        ref={ref}
        className={`w-full text-xs font-libertinus-sans bg-base-200 border rounded px-2 py-1 outline-none placeholder:text-base-content/25 ${error ? "border-error" : "border-base-300"}`}
        value={value ?? ""}
        placeholder="e.g. morning AND in-kichijoji"
        onChange={(e) => {
          onChange(e.target.value || null);
          setCursor(e.target.selectionStart ?? 0);
          setActiveIdx(0);
          setShowAll(false);
          setOpen(true);
        }}
        onClick={(e) => {
          setCursor((e.target as HTMLInputElement).selectionStart ?? 0);
          setOpen(true);
        }}
        onKeyDown={(e) => {
          if (e.key === "Tab" && !isOpen && !info) {
            e.preventDefault();
            setShowAll(true);
            setOpen(true);
            return;
          }
          if (!isOpen) return;
          if (e.key === "ArrowDown") {
            e.preventDefault();
            setActiveIdx((i) => Math.min(i + 1, suggestions.length - 1));
          }
          if (e.key === "ArrowUp") {
            e.preventDefault();
            setActiveIdx((i) => Math.max(i - 1, 0));
          }
          if (e.key === "Enter" || e.key === "Tab") {
            e.preventDefault();
            commit(suggestions[activeIdx]);
          }
          if (e.key === "Escape") {
            setOpen(false);
            setShowAll(false);
          }
        }}
        onFocus={(e) => {
          setCursor(e.target.selectionStart ?? 0);
          setOpen(true);
        }}
      />
      {error && <div className="text-[10px] text-error mt-1">{error}</div>}
      {isOpen && (
        <div className="absolute top-full left-0 mt-1 w-full bg-base-100 border border-base-300 rounded-lg shadow-xl z-20 overflow-hidden">
          <div className="max-h-44 overflow-y-auto">
            {suggestions.map((s, i) => (
              <button
                key={s}
                type="button"
                className={`px-2.5 py-1.5 text-xs font-libertinus-sans cursor-pointer w-full text-left ${i === activeIdx ? "bg-base-200" : "hover:bg-base-200"}`}
                onMouseDown={(e) => {
                  e.preventDefault();
                  commit(s);
                }}
              >
                {s}
              </button>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}

// ── TaskEditModal ─────────────────────────────────────────────────────────────

export function TaskEditModal({
  item,
  onSave,
  onClose,
  offerOptions,
  tagOptions,
  allTagOptions,
}: {
  item: SlotItem;
  onSave: (updated: SlotItem) => void;
  onClose: () => void;
  offerOptions: string[];
  tagOptions: string[];
  allTagOptions: string[];
}) {
  const [draft, setDraft] = useState(item);
  const textRef = useRef<HTMLTextAreaElement>(null);

  useEffect(() => {
    textRef.current?.focus();
    textRef.current?.select();
  }, []);

  let requiresError: string | null = null;
  if (draft.requires?.trim()) {
    try {
      evaluateRequires(draft.requires, []);
    } catch (e) {
      requiresError = (e as Error).message;
    }
  }

  const isDirty = JSON.stringify(draft) !== JSON.stringify(item);
  const save = () => {
    if (!requiresError) {
      onSave(draft);
      onClose();
    }
  };
  const { prompt: promptDiscard, modal: discardModal } =
    useDiscardConfirm(onClose);
  const handleClose = () => {
    if (isDirty) promptDiscard();
    else onClose();
  };

  return (
    <>
      <Modal
        width="w-96"
        gap="gap-4"
        canDismiss={!requiresError}
        onClose={handleClose}
      >
        <textarea
          ref={textRef}
          value={draft.text ?? ""}
          onChange={(e) => setDraft((d) => ({ ...d, text: e.target.value }))}
          className="font-libertinus text-lg leading-snug bg-transparent outline-none resize-none border-b border-base-300 focus:border-base-content/40 pb-0.5 w-full"
          rows={1}
        />
        <TagPicker
          label="Satisfies"
          values={draft.satisfies}
          options={tagOptions}
          onChange={(v) => setDraft((d) => ({ ...d, satisfies: v }))}
        />
        <TagPicker
          label="Applies"
          values={draft.applies}
          options={allTagOptions}
          onChange={(v) => setDraft((d) => ({ ...d, applies: v }))}
        />
        <div>
          <div className="text-[10px] font-libertinus-sans small-caps font-normal text-base-content/40 mb-1.5">
            Requires
          </div>
          <RequiresInput
            value={draft.requires}
            options={offerOptions}
            error={requiresError}
            onChange={(v) => setDraft((d) => ({ ...d, requires: v }))}
          />
        </div>
        <div className="flex items-center justify-between pt-1">
          <div className="flex gap-4">
            <label className="flex items-center gap-2 cursor-pointer select-none">
              <input
                type="checkbox"
                checked={!!draft.important}
                onChange={(e) =>
                  setDraft((d) => ({ ...d, important: e.target.checked }))
                }
                className="checkbox checkbox-sm"
              />
              <span className="text-sm font-libertinus-sans font-medium">
                Important
              </span>
            </label>
            <label className="flex items-center gap-2 cursor-pointer select-none">
              <input
                type="checkbox"
                checked={!!draft.appointment}
                onChange={(e) =>
                  setDraft((d) => ({ ...d, appointment: e.target.checked }))
                }
                className="checkbox checkbox-sm"
              />
              <span className="text-sm font-libertinus-sans font-medium">
                Appointment
              </span>
            </label>
          </div>
          <button
            type="button"
            onClick={save}
            disabled={!!requiresError}
            className="px-3 py-1 rounded-lg bg-base-content text-base-100 text-sm font-libertinus-sans font-medium disabled:opacity-30 disabled:cursor-not-allowed"
          >
            Save
          </button>
        </div>
      </Modal>
      {discardModal}
    </>
  );
}
