import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Pencil, X } from "lucide-react";
import React, { useEffect, useRef, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { isoFromYMD, ymdFromIso } from "../lib/dateNav";
import {
  deleteSlotTrack,
  fetchAllTags,
  fetchAppSettings,
  fetchDefaultDayTags,
  fetchDefaultQuote,
  fetchDefaultSlotTargets,
  fetchSlotTracks,
  saveAppSettings,
  saveDefaultDayTags,
  saveDefaultQuote,
  saveDefaultSlotTargets,
  saveSlotTracks,
} from "../api/config";
import { createWeek, fetchWeeks } from "../api/weeks";
import {
  ConfirmModal,
  useConfirm,
  useDiscardConfirm,
} from "../components/Modal";
import { RoutineStructureList } from "../components/RoutineStructureList";
import { TagPicker } from "../components/TagPicker";
import WeekLayout from "../components/WeekLayout";
import { IMPLICIT_DAY_TAGS } from "../lib/buildCols";
import type { WeekSummary } from "../types";

const DAY_NAMES = [
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
  "Sunday",
];

function nextMonday(): string {
  const d = new Date();
  const day = d.getDay();
  const daysUntilMonday = day === 0 ? 1 : 8 - day;
  d.setDate(d.getDate() + daysUntilMonday);
  return d.toISOString().slice(0, 10);
}

// ── DefaultSection wrapper ────────────────────────────────────────────────────

function DefaultSection({
  title,
  children,
  onEditStart,
  onSave,
  canSave = true,
}: {
  title: string;
  children: (editing: boolean, markDirty: () => void) => React.ReactNode;
  onEditStart?: () => void;
  onSave: () => Promise<void>;
  canSave?: boolean;
}) {
  const [editing, setEditing] = useState(false);
  const [dirty, setDirty] = useState(false);
  const [confirmingSave, setConfirmingSave] = useState(false);
  const [saving, setSaving] = useState(false);

  const markDirty = () => setDirty(true);
  const handleEdit = () => {
    onEditStart?.();
    setEditing(true);
    setDirty(false);
  };
  const handleCancel = () => {
    setEditing(false);
    setDirty(false);
  };
  const handleSave = async () => {
    setSaving(true);
    try {
      await onSave();
      setEditing(false);
      setConfirmingSave(false);
      setDirty(false);
    } finally {
      setSaving(false);
    }
  };
  const { prompt: promptDiscard, modal: discardModal } =
    useDiscardConfirm(handleCancel);
  const handleXClick = () => {
    dirty ? promptDiscard() : handleCancel();
  };

  return (
    <section>
      <div className="flex items-center gap-2 mb-2">
        <button
          type="button"
          onClick={editing ? handleXClick : handleEdit}
          className="text-base-content/30 hover:text-base-content transition-colors"
        >
          {editing ? <X size={13} /> : <Pencil size={13} />}
        </button>
        <h2 className="font-libertinus-sans text-lg font-semibold">{title}</h2>
      </div>
      {children(editing, markDirty)}
      {editing && (
        <button
          type="button"
          onClick={() => setConfirmingSave(true)}
          disabled={!canSave}
          className="mt-2 text-xs font-medium text-base-content/40 hover:text-base-content disabled:opacity-30 disabled:cursor-not-allowed"
        >
          Save
        </button>
      )}
      {confirmingSave && (
        <ConfirmModal
          message={`Save changes to ${title}?`}
          confirmLabel="Save"
          saving={saving}
          onConfirm={handleSave}
          onCancel={() => setConfirmingSave(false)}
        />
      )}
      {discardModal}
    </section>
  );
}

// ── Read-only views ───────────────────────────────────────────────────────────

function QuoteView({ text, author }: { text: string; author: string }) {
  if (!text)
    return <p className="text-sm text-base-content/30 italic">(none set)</p>;
  return (
    <div>
      <p className="text-sm font-libertinus italic">"{text}"</p>
      {author && (
        <p className="text-xs text-base-content/50 mt-1">— {author}</p>
      )}
    </div>
  );
}

function TagChip({ label, implicit }: { label: string; implicit?: boolean }) {
  return (
    <span
      className={`inline-flex items-center px-1.5 py-0.5 rounded-md border text-xs font-libertinus-sans ${implicit ? "bg-base-200 border-base-300 text-base-content/30" : "bg-base-200 border-base-300 text-base-content/70"}`}
    >
      {label}
    </span>
  );
}

function DayTagsView({ tags }: { tags: Record<string, string[]> }) {
  return (
    <div className="flex flex-col gap-2">
      {DAY_NAMES.map((name, i) => {
        const dow = i + 1;
        const implicit = IMPLICIT_DAY_TAGS[dow];
        const custom = (tags?.[String(dow)] ?? []).filter(
          (t) => !implicit.includes(t),
        );
        return (
          <div key={i} className="flex gap-3 items-center">
            <span className="w-20 text-sm text-base-content/60 font-libertinus-sans shrink-0">
              {name}
            </span>
            <div className="flex flex-wrap gap-1">
              {implicit.map((t) => (
                <TagChip key={t} label={t} implicit />
              ))}
              {custom.map((t) => (
                <TagChip key={t} label={t} />
              ))}
            </div>
          </div>
        );
      })}
    </div>
  );
}

// ── Generic keyed-row table (view + edit in one) ──────────────────────────────

type ColSpec = {
  field: string;
  header: string;
  width: string;
  mono?: boolean;
  required?: boolean;
  renderView?: (value: string) => React.ReactNode;
  renderEdit?: (
    value: string,
    onChange: (v: string) => void,
    rows: KRow[],
  ) => React.ReactNode;
};
type KRow = { key: string } & Record<string, string>;

const INPUT_BASE =
  "outline-none bg-transparent text-sm border border-transparent rounded px-1 -mx-1 w-full";
const INPUT_EDIT = "hover:border-base-300 focus:border-base-content/40";

function KeyedRowTable({
  rows: initialRows,
  columns,
  editing,
  onChange,
  onValidChange,
  onDeleteExisting,
  addLabel = "+ Add",
}: {
  rows: KRow[];
  columns: ColSpec[];
  editing: boolean;
  onChange: (rows: KRow[]) => void;
  onValidChange?: (valid: boolean) => void;
  onDeleteExisting?: (key: string) => void;
  addLabel?: string;
}) {
  const [editRows, setEditRows] = useState<KRow[]>(initialRows);
  const rows = editing ? editRows : initialRows;
  const existingKeys = new Set(initialRows.map((r) => r.key));

  useEffect(() => {
    if (editing) setEditRows(initialRows);
  }, [editing]);

  const update = (next: KRow[]) => {
    setEditRows(next);
    onChange(next);
    onValidChange?.(
      next.every((r) =>
        columns
          .filter((c) => c.required)
          .every((c) => (r[c.field] ?? "").trim() !== ""),
      ),
    );
  };
  const remove = (i: number) => {
    const row = editRows[i];
    if (onDeleteExisting && row.key && existingKeys.has(row.key)) {
      onDeleteExisting(row.key);
    } else {
      update(editRows.filter((_, j) => j !== i));
    }
  };
  const set = (i: number, patch: Partial<KRow>) =>
    update(
      editRows.map((r, j) => (j === i ? ({ ...r, ...patch } as KRow) : r)),
    );

  if (!rows.length && !editing)
    return <p className="text-sm text-base-content/30 italic">(none)</p>;

  const gridCols = `8rem ${columns.map((c) => c.width).join(" ")}${editing ? " 1.5rem" : ""}`;

  return (
    <div>
      <div
        className="grid gap-x-3 gap-y-0.5 items-baseline"
        style={{ gridTemplateColumns: gridCols }}
      >
        <React.Fragment>
          <span className="text-xs font-medium text-base-content/40 pb-1">
            Key
          </span>
          {columns.map((col) => (
            <span
              key={col.field}
              className="text-xs font-medium text-base-content/40 pb-1"
            >
              {col.header}
            </span>
          ))}
          {editing && <span />}
        </React.Fragment>
        {rows.map((r, i) => (
          <React.Fragment key={i}>
            {editing ? (
              <input
                value={r.key}
                onChange={(e) => set(i, { key: e.target.value })}
                className={`${INPUT_BASE} font-mono text-sm ${INPUT_EDIT}`}
              />
            ) : (
              <span className="font-mono text-[0.78rem] bg-base-300 rounded px-1 self-center w-fit">
                {r.key}
              </span>
            )}
            {columns.map((col) => {
              if (editing && col.renderEdit)
                return (
                  <div key={col.field}>
                    {col.renderEdit(
                      r[col.field] ?? "",
                      (v) => set(i, { [col.field]: v }),
                      rows,
                    )}
                  </div>
                );
              if (!editing && col.renderView)
                return (
                  <div key={col.field}>
                    {col.renderView(r[col.field] ?? "")}
                  </div>
                );
              return (
                <input
                  key={col.field}
                  value={r[col.field] ?? ""}
                  readOnly={!editing}
                  onChange={(e) => set(i, { [col.field]: e.target.value })}
                  className={`${INPUT_BASE} ${col.mono ? "font-mono text-base-content/60" : ""} ${editing ? `${INPUT_EDIT} ${col.required && !(r[col.field] ?? "").trim() ? "border-error" : ""}` : "caret-transparent cursor-text"}`}
                />
              );
            })}
            {editing && (
              <button
                type="button"
                onClick={() => remove(i)}
                className="text-base-content/30 hover:text-error text-base leading-none"
              >
                ×
              </button>
            )}
          </React.Fragment>
        ))}
      </div>
      {editing && (
        <button
          type="button"
          onClick={() =>
            update([
              ...rows,
              {
                key: "",
                ...Object.fromEntries(
                  columns.map((c) => [c.field, ""] as [string, string]),
                ),
              } as KRow,
            ])
          }
          className="mt-1 text-xs text-base-content/40 hover:text-base-content"
        >
          {addLabel}
        </button>
      )}
    </div>
  );
}

// ── Slot Tracks ───────────────────────────────────────────────────────────────

const TRACK_COLS: ColSpec[] = [
  { field: "label", header: "Label", width: "9rem", required: true },
  {
    field: "offers",
    header: "Offers",
    width: "1fr",
    renderView: (v) =>
      v ? (
        <div className="flex flex-wrap gap-1">
          {v
            .split(/\s+/)
            .filter(Boolean)
            .map((o) => (
              <TagChip key={o} label={o} />
            ))}
        </div>
      ) : (
        <></>
      ),
    renderEdit: (v, onChange, rows) => {
      const allOffers = [
        ...new Set(
          rows.flatMap((r) => (r.offers ?? "").split(/\s+/).filter(Boolean)),
        ),
      ];
      const values = v.split(/\s+/).filter(Boolean);
      return (
        <TagPicker
          label=""
          values={values}
          options={allOffers}
          onChange={(tags) => onChange(tags.join(" "))}
        />
      );
    },
  },
];

function tracksFromData(data: Record<string, unknown>): KRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>;
    return {
      key,
      label: String(c.label ?? ""),
      offers: ((c.offers as string[] | undefined) ?? []).join(" "),
      _scope: String((c.scope as string | undefined) ?? "day"),
    };
  });
}

function tracksToData(rows: KRow[]): Record<string, unknown> {
  return Object.fromEntries(
    rows.map((r) => [
      r.key,
      {
        label: r.label,
        scope: r._scope || "day",
        offers: r.offers.trim().split(/\s+/).filter(Boolean),
      },
    ]),
  );
}

// ── Scheduling Targets ────────────────────────────────────────────────────────

const TARGET_COLS: ColSpec[] = [
  { field: "label", header: "Label", width: "9rem" },
  { field: "target", header: "Target", width: "6rem", mono: true },
];

function targetsFromData(data: Record<string, unknown>): KRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>;
    return {
      key,
      label: String(c.label ?? ""),
      target: String(c.target ?? ""),
    };
  });
}

function targetsToData(rows: KRow[]): Record<string, unknown> {
  return Object.fromEntries(
    rows.map((r) => {
      const entry: Record<string, unknown> = { label: r.label };
      if (r.target.trim() !== "") entry.target = r.target.trim();
      return [r.key, entry];
    }),
  );
}

// ── Week Dropdown ─────────────────────────────────────────────────────────────

function WeekDropdown({
  weeks,
  selectedDate,
}: {
  weeks: WeekSummary[];
  selectedDate: string | undefined;
}) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const navigate = useNavigate();
  const sorted = [...weeks].sort((a, b) =>
    b.start_date.localeCompare(a.start_date),
  );
  const selected = weeks.find((w) => w.start_date === selectedDate);

  useEffect(() => {
    const handler = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node))
        setOpen(false);
    };
    document.addEventListener("mousedown", handler);
    return () => document.removeEventListener("mousedown", handler);
  }, []);

  return (
    <div ref={ref} className="relative">
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        className="border border-base-300 rounded-lg px-2 py-1 text-sm font-libertinus-sans bg-base-100 flex items-center gap-2 whitespace-nowrap hover:border-base-content/40"
      >
        <span>
          {selected
            ? `${selected.start_date} – ${selected.end_date}`
            : "Select week"}
        </span>
        <span className="text-base-content/40 text-xs">▾</span>
      </button>
      {open && (
        <div className="absolute top-full mt-1 left-0 z-10 bg-base-100 border border-base-300 rounded-lg shadow-lg flex flex-col gap-0.5 p-1 max-h-64 overflow-y-auto">
          {sorted.map((w) => (
            <button
              key={w.start_date}
              type="button"
              onClick={() => {
                navigate(`/planner/week/${ymdFromIso(w.start_date)}/admin`);
                setOpen(false);
              }}
              className={`px-3 py-1.5 rounded-md text-sm font-libertinus-sans whitespace-nowrap text-left hover:bg-base-200 ${w.start_date === selectedDate ? "bg-base-200" : ""}`}
            >
              {w.start_date} – {w.end_date}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

// ── Structure Panel ───────────────────────────────────────────────────────────

function StructurePanel() {
  return (
    <div className="p-8 flex flex-col gap-3">
      <h2 className="font-libertinus-sans text-lg font-semibold mb-1">
        Structure
      </h2>
      <RoutineStructureList />
    </div>
  );
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function AdminPage() {
  const { year, month, day } = useParams<{ year: string; month: string; day: string }>();
  const startDate = isoFromYMD(year!, month!, day!);
  const qc = useQueryClient();

  // ── Global queries ──────────────────────────────────────────────────────────
  const { data: weeks } = useQuery({
    queryKey: ["weeks"],
    queryFn: fetchWeeks,
  });
  const { data: defaultTags } = useQuery({
    queryKey: ["default-day-tags"],
    queryFn: fetchDefaultDayTags,
  });
  const { data: defaultQuote } = useQuery({
    queryKey: ["default-quote"],
    queryFn: fetchDefaultQuote,
  });
  const { data: slotTracks } = useQuery({
    queryKey: ["slot-tracks"],
    queryFn: fetchSlotTracks,
  });
  const { confirm: confirmDeleteSlot, modal: deleteSlotModal } = useConfirm();
  const { data: schedulingTargets } = useQuery({
    queryKey: ["default-slot-targets"],
    queryFn: fetchDefaultSlotTargets,
  });
  const { data: allTags = [] } = useQuery({
    queryKey: ["tags"],
    queryFn: fetchAllTags,
  });

  const { data: appSettings = {} } = useQuery({
    queryKey: ["app-settings"],
    queryFn: fetchAppSettings,
  });

  // ── Draft state for defaults (populated on Edit, committed on confirm) ──────
  const [draftQuoteText, setDraftQuoteText] = useState("");
  const [draftQuoteAuthor, setDraftQuoteAuthor] = useState("");
  const draftTrackRows = useRef<KRow[]>([]);
  const stashedWeekRows = useRef<KRow[]>([]);
  const [tracksValid, setTracksValid] = useState(true);
  const draftTargetRows = useRef<KRow[]>([]);
  const [draftDayTags, setDraftDayTags] = useState<Record<string, string[]>>(
    {},
  );

  // ── Week creation ───────────────────────────────────────────────────────────
  const [newDate, setNewDate] = useState(nextMonday);
  const weekExists = (weeks ?? []).some((w) => w.start_date === newDate);
  const [creating, setCreating] = useState(false);
  const [createError, setCreateError] = useState<string | null>(null);

  const handleCreate = async () => {
    setCreating(true);
    setCreateError(null);
    try {
      await createWeek(newDate);
      await qc.invalidateQueries({ queryKey: ["weeks"] });
      setNewDate(nextMonday());
    } catch (e: unknown) {
      setCreateError(e instanceof Error ? e.message : "Failed");
    } finally {
      setCreating(false);
    }
  };

  return (
    <WeekLayout>
      <div className="h-full overflow-y-auto">
        <div className="min-h-full grid grid-cols-[3fr_3fr_1fr] divide-x divide-base-300">
          {/* ── Left: Defaults ───────────────────────────────────────── */}
          <div className="p-8 flex flex-col gap-10">
            {/* Default Quote */}
            <DefaultSection
              title="Default Quote"
              onEditStart={() => {
                setDraftQuoteText(defaultQuote?.text ?? "");
                setDraftQuoteAuthor(defaultQuote?.author ?? "");
              }}
              onSave={async () => {
                await saveDefaultQuote(draftQuoteText, draftQuoteAuthor);
                qc.invalidateQueries({ queryKey: ["default-quote"] });
              }}
            >
              {(editing, markDirty) =>
                editing ? (
                  <div className="flex flex-col gap-2">
                    <textarea
                      value={draftQuoteText}
                      onChange={(e) => {
                        setDraftQuoteText(e.target.value);
                        markDirty();
                      }}
                      placeholder="Quote text…"
                      rows={3}
                      className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus bg-base-100 resize-none outline-none focus:border-base-content/40"
                    />
                    <input
                      value={draftQuoteAuthor}
                      onChange={(e) => {
                        setDraftQuoteAuthor(e.target.value);
                        markDirty();
                      }}
                      placeholder="Author…"
                      className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus-sans bg-base-100 outline-none focus:border-base-content/40"
                    />
                  </div>
                ) : (
                  <QuoteView
                    text={defaultQuote?.text ?? ""}
                    author={defaultQuote?.author ?? ""}
                  />
                )
              }
            </DefaultSection>

            {/* Default Day Tags */}
            <DefaultSection
              title="Default Day Tags"
              onEditStart={() => setDraftDayTags(defaultTags ?? {})}
              onSave={async () => {
                await saveDefaultDayTags(draftDayTags);
                qc.invalidateQueries({ queryKey: ["default-day-tags"] });
              }}
            >
              {(editing, markDirty) =>
                editing ? (
                  <div className="flex flex-col gap-2">
                    {DAY_NAMES.map((name, i) => {
                      const dow = i + 1;
                      const implicit = IMPLICIT_DAY_TAGS[dow];
                      const custom = (draftDayTags[String(dow)] ?? []).filter(
                        (t) => !implicit.includes(t),
                      );
                      return (
                        <div key={dow} className="flex items-center gap-4">
                          <span className="text-sm font-libertinus-sans w-20 shrink-0 text-base-content/60">
                            {name}
                          </span>
                          <div className="flex flex-wrap gap-1 items-center">
                            {implicit.map((t) => (
                              <TagChip key={t} label={t} implicit />
                            ))}
                            <TagPicker
                              label=""
                              values={custom}
                              options={allTags.filter(
                                (t) => !implicit.includes(t),
                              )}
                              onChange={(tags: string[]) => {
                                setDraftDayTags((prev) => ({
                                  ...prev,
                                  [String(dow)]: tags,
                                }));
                                markDirty();
                              }}
                            />
                          </div>
                        </div>
                      );
                    })}
                  </div>
                ) : (
                  <DayTagsView tags={defaultTags ?? {}} />
                )
              }
            </DefaultSection>

            {/* Scheduling Targets */}
            <DefaultSection
              title="Scheduling Targets"
              onEditStart={() => {
                draftTargetRows.current = targetsFromData(
                  schedulingTargets ?? {},
                );
              }}
              onSave={async () => {
                await saveDefaultSlotTargets(
                  targetsToData(draftTargetRows.current),
                );
                qc.invalidateQueries({ queryKey: ["default-slot-targets"] });
              }}
            >
              {(editing, markDirty) => (
                <KeyedRowTable
                  rows={targetsFromData(schedulingTargets ?? {})}
                  columns={TARGET_COLS}
                  editing={editing}
                  onChange={(rows) => {
                    draftTargetRows.current = rows;
                    markDirty();
                  }}
                  addLabel="+ Add target"
                />
              )}
            </DefaultSection>
          </div>

          {/* ── Right: Week-specific ─────────────────────────────────── */}
          <div className="p-8 flex flex-col gap-10">
            {/* Weeks */}
            <section>
              <h2 className="font-libertinus-sans text-lg font-semibold mb-4">
                Weeks
              </h2>
              <div className="flex items-center gap-3 flex-wrap">
                <WeekDropdown weeks={weeks ?? []} selectedDate={startDate} />
                <input
                  type="date"
                  value={newDate}
                  onChange={(e) => setNewDate(e.target.value)}
                  className="border border-base-300 rounded-lg px-2 py-1 text-sm bg-base-100"
                />
                <button
                  type="button"
                  onClick={handleCreate}
                  disabled={creating || weekExists}
                  className="px-3 py-1.5 rounded-lg bg-base-content text-base-100 text-sm font-libertinus-sans font-medium disabled:opacity-50"
                >
                  {creating ? "Creating…" : "Create Week"}
                </button>
                {weekExists && (
                  <span className="text-base-content/40 text-sm">
                    already exists
                  </span>
                )}
                {!weekExists && createError && (
                  <span className="text-error text-sm">{createError}</span>
                )}
              </div>
            </section>

            {/* App Settings */}
            <section>
              <h2 className="font-libertinus-sans text-lg font-semibold mb-3">
                Settings
              </h2>
              <div className="flex flex-col gap-3">
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["routine_freeze_today"] !== "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "false" : "true";
                      await saveAppSettings({ routine_freeze_today: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Structure DnD active for today</span>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["show_agenda_tab"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ show_agenda_tab: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Show Agenda tab</span>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["show_worksheet_tab"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ show_worksheet_tab: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Show Worksheet tab</span>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["show_structure_tab"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ show_structure_tab: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Show Structure tab</span>
                </label>
                <label className="flex items-center gap-3 select-none">
                  <span className="text-sm">Frontend Logging</span>
                  <select
                    value={appSettings["fe_debug_level"] ?? ""}
                    onChange={async (e) => {
                      await saveAppSettings({ fe_debug_level: e.target.value });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="border border-base-300 rounded px-2 py-0.5 text-sm bg-base-100 outline-none focus:border-base-content/40"
                  >
                    <option value="">Off</option>
                    <option value="normal">Normal</option>
                    <option value="verbose">Verbose</option>
                  </select>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["pdf_tomorrow_only"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ pdf_tomorrow_only: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">PDF pane shows tomorrow only</span>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["show_classic_tab"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ show_classic_tab: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Show Classic tab</span>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["show_dense_tab"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ show_dense_tab: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Show Dense tab</span>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["show_7days_tab"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ show_7days_tab: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Show 7 Days tab</span>
                </label>
                <label className="flex items-center gap-3 cursor-pointer select-none">
                  <input
                    type="checkbox"
                    checked={appSettings["show_5days_tab"] === "true"}
                    onChange={async (e) => {
                      const val = e.target.checked ? "true" : "false";
                      await saveAppSettings({ show_5days_tab: val });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="checkbox checkbox-sm"
                  />
                  <span className="text-sm">Show 5 Days tab</span>
                </label>
                <label className="flex items-center gap-3 select-none">
                  <span className="text-sm">Default Layout</span>
                  <select
                    value={appSettings["default_layout"] ?? ""}
                    onChange={async (e) => {
                      await saveAppSettings({ default_layout: e.target.value });
                      qc.invalidateQueries({ queryKey: ["app-settings"] });
                    }}
                    className="border border-base-300 rounded px-2 py-0.5 text-sm bg-base-100 outline-none focus:border-base-content/40"
                  >
                    <option value="">Flow</option>
                    <option value="pinned">Pinned</option>
                    <option value="crammed">Crammed</option>
                  </select>
                </label>
              </div>
            </section>

            {/* Slot Tracks */}
            <DefaultSection
              title="Slot Tracks"
              canSave={tracksValid}
              onEditStart={() => {
                const all = tracksFromData(slotTracks ?? {});
                stashedWeekRows.current = all.filter(
                  (r) => r._scope === "week",
                );
                draftTrackRows.current = all.filter((r) => r._scope !== "week");
                setTracksValid(true);
              }}
              onSave={async () => {
                await saveSlotTracks(
                  tracksToData([
                    ...stashedWeekRows.current,
                    ...draftTrackRows.current,
                  ]),
                );
                qc.invalidateQueries({ queryKey: ["slot-tracks"] });
              }}
            >
              {(editing, markDirty) => (
                <KeyedRowTable
                  rows={tracksFromData(slotTracks ?? {}).filter(
                    (r) => r._scope !== "week",
                  )}
                  columns={TRACK_COLS}
                  editing={editing}
                  onChange={(rows) => {
                    draftTrackRows.current = rows;
                    markDirty();
                  }}
                  onValidChange={setTracksValid}
                  onDeleteExisting={(key) =>
                    confirmDeleteSlot(async () => {
                      await deleteSlotTrack(key);
                      qc.invalidateQueries({ queryKey: ["slot-tracks"] });
                    })
                  }
                  addLabel="+ Add slot"
                />
              )}
            </DefaultSection>
          </div>

          {/* ── Structure editor ─────────────────────────────────────── */}
          <StructurePanel />
        </div>
      </div>
      {deleteSlotModal}
    </WeekLayout>
  );
}
