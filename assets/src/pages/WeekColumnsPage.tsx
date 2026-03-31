import {
  type CollisionDetection,
  closestCenter,
  DndContext,
  type DragEndEvent,
  type DragOverEvent,
  DragOverlay,
  type DragStartEvent,
  getFirstCollision,
  PointerSensor,
  pointerWithin,
  useDroppable,
  useSensor,
  useSensors,
} from "@dnd-kit/core";
import {
  arrayMove,
  SortableContext,
  verticalListSortingStrategy,
} from "@dnd-kit/sortable";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Eye, EyeOff } from "lucide-react";
import type { ReactNode } from "react";
import { useEffect, useRef, useState } from "react";
import { useParams } from "react-router-dom";
import { fetchAllTags } from "../api/config";
import {
  dndDebug,
  joinPlannerChannel,
  type PlannerPush,
} from "../api/planner_channel";
import { fetchWeek, fetchWeeks } from "../api/weeks";
import { DayTagsModal, IMPLICIT_DAY_TAGS } from "../components/DayTagsModal";
import { Modal, useDiscardConfirm } from "../components/Modal";
import { TagPicker } from "../components/TagPicker";
import {
  AddTaskInput,
  DropPlaceholder,
  INLAID_BOX,
  INLAID_LABEL,
  SortableTaskItem,
  TaskCard,
} from "../components/TaskDnd";
import { WeekDayColumn } from "../components/WeekDayColumn";
import WeekLayout from "../components/WeekLayout";
import { evaluateRequires, tryEvaluateRequires } from "../lib/requiresExpr";
import type { SlotTrackCfg, Week } from "../types";

// ── Types ─────────────────────────────────────────────────────────────────────

// ── Branded ID types ──────────────────────────────────────────────────────────
// SlotId  = "<name>:<dayId>"          e.g. "main_tasks:5101"
// ItemId  = "<slotId>:<order_key>"    e.g. "main_tasks:5101:000004"
// active.id is always ItemId; over.id is SlotId | ItemId.

type SlotId = string & { readonly _brand: "SlotId" };
type ItemId = string & { readonly _brand: "ItemId" };

const asSlotId = (s: string): SlotId => s as SlotId;
const asItemId = (s: string): ItemId => s as ItemId;

// ── Domain types ──────────────────────────────────────────────────────────────

type SlotItem = {
  id: ItemId;
  taskId: number;
  containerId: number;
  text: string;
  important?: boolean;
  appointment?: boolean;
  satisfies: string[];
  applies: string[];
  requires: string | null;
  prefers: string[];
};
type Slot = {
  id: SlotId;
  containerId: number;
  label: string;
  items: SlotItem[];
  offers: string[];
  hidden?: boolean;
};
type AgendaItem = { text: string; bold: boolean };
type DayCol = {
  id: string;
  dayId: number | null;
  header: string;
  subHeader?: string;
  date?: string;
  slots: Slot[];
  tags: string[];
  customTags: string[];
  appliedTags: string[];
  dayOffers: string[];
  agendaItems: AgendaItem[];
  layoutPinnedMismatch: boolean;
};

// ── Data ──────────────────────────────────────────────────────────────────────

const DAY_NAMES = [
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
  "Sunday",
];

function sortedItems(
  tasks: {
    id: number;
    container_id: number;
    order_key: string;
    text: string | null;
    important?: boolean;
    appointment?: boolean;
    satisfies?: string[];
    applies?: string[];
    requires?: string | null;
    prefers?: string[];
  }[],
  prefix: SlotId,
): SlotItem[] {
  return [...tasks]
    .sort((a, b) => a.order_key.localeCompare(b.order_key))
    .map((t) => ({
      id: asItemId(`${prefix}:${t.order_key}`),
      taskId: t.id,
      containerId: t.container_id,
      text: t.text ?? "",
      important: t.important,
      appointment: t.appointment,
      satisfies: t.satisfies ?? [],
      applies: t.applies ?? [],
      requires: t.requires ?? null,
      prefers: t.prefers ?? [],
    }));
}

// ── Slot matching ──────────────────────────────────────────────────────────────

function prefersMatch(offers: string[], wanted: string[]) {
  return (
    wanted.length > 0 &&
    (offers.includes("*") || wanted.some((p) => offers.includes(p)))
  );
}

function buildCols(
  week: Week,
  nextWeek: Week | undefined,
  slotRegistry: Record<string, SlotTrackCfg>,
): DayCol[] {
  const inbox = week.week_slots.find((s) => s.slot_type === "inbox");
  const nextInbox = nextWeek?.week_slots.find((s) => s.slot_type === "inbox");

  const inboxContainerId = inbox?.container_id ?? 0;
  const inboxCol: DayCol = {
    id: "inbox",
    dayId: null,
    header: "Inbox",
    slots: [
      {
        id: asSlotId("inbox-slot"),
        containerId: inboxContainerId,
        label: "Inbox",
        items: sortedItems(inbox?.tasks ?? [], asSlotId("inbox-slot")),
        offers: ["*"],
      },
    ],
    tags: [],
    customTags: [],
    appliedTags: [],
    dayOffers: [],
    agendaItems: [],
    layoutPinnedMismatch: false,
  };

  const dayCols: DayCol[] = week.days.map((day) => {
    const insertionsByName = Object.fromEntries(
      day.insertions.map((ins) => [ins.name, ins]),
    );
    const visibleNames = new Set(day.slot_order);
    const allDaySlotId = asSlotId(`day_tags:${day.id}`);
    const allDaySlot: Slot = {
      id: allDaySlotId,
      containerId: day.day_tags_container_id,
      label: "Day Tags",
      items: sortedItems(day.day_tasks ?? [], allDaySlotId),
      offers: slotRegistry["day_tags"]?.offers ?? ["day-tag"],
    };
    // Build ordered slot list from full_slot_order; hidden slots only included when non-empty
    const orderedSlots: Slot[] = (day.full_slot_order ?? day.slot_order)
      .filter((name) => {
        if (!slotRegistry[name] || !insertionsByName[name]?.container_id)
          return false;
        return (
          visibleNames.has(name) ||
          (insertionsByName[name]?.tasks?.length ?? 0) > 0
        );
      })
      .map((name) => {
        const ins = insertionsByName[name];
        const hidden = !visibleNames.has(name);
        const offers = [
          ...(slotRegistry[name].offers ?? []),
          ...(IMPLICIT_DAY_TAGS[day.day_of_week] ?? []),
          ...day.day_offers,
        ];
        const slotId = asSlotId(`${name}:${day.id}`);
        const items = sortedItems(ins?.tasks ?? [], slotId);
        return {
          id: slotId,
          containerId: ins.container_id,
          label: slotRegistry[name].label ?? name,
          items,
          offers,
          hidden,
        };
      });
    const slots: Slot[] = [allDaySlot, ...orderedSlots];
    const d = new Date(day.date + "T00:00:00");
    const subHeader = `${d.getMonth() + 1}/${d.getDate()}`;
    const implicit = IMPLICIT_DAY_TAGS[day.day_of_week] ?? [];
    const customTags = (day.tags ?? []).filter((t) => !implicit.includes(t));
    const customTagSet = new Set(customTags);
    const appliedTags = [
      ...new Set(slots.flatMap((s) => s.items.flatMap((i) => i.applies))),
    ].filter((t) => !customTagSet.has(t));
    const hasLayoutPinned = (day.tags ?? []).includes("layout-pinned");
    const pinCount = (day.resolved_routines ?? []).filter(
      (r) => r.new_column,
    ).length;
    const layoutPinnedMismatch = hasLayoutPinned && pinCount !== 2;
    return {
      id: `day-${day.id}`,
      dayId: day.id,
      header: DAY_NAMES[day.day_of_week - 1],
      subHeader,
      date: day.date,
      slots,
      tags: day.tags,
      customTags,
      appliedTags,
      dayOffers: day.day_offers ?? [],
      agendaItems: day.agenda_items,
      layoutPinnedMismatch,
    };
  });

  const nextContainerId = nextInbox?.container_id ?? 0;
  const nextCol: DayCol = {
    id: "next-week",
    dayId: null,
    header: "Next Week",
    slots: nextContainerId
      ? [
          {
            id: asSlotId("next-slot"),
            containerId: nextContainerId,
            label: "Next Week",
            items: sortedItems(nextInbox?.tasks ?? [], asSlotId("next-slot")),
            offers: ["*"],
          },
        ]
      : [],
    tags: [],
    customTags: [],
    appliedTags: [],
    dayOffers: [],
    agendaItems: [],
    layoutPinnedMismatch: false,
  };

  return [inboxCol, ...dayCols, nextCol];
}

// ── Column shell ──────────────────────────────────────────────────────────────

function Column({
  label,
  subLabel,
  badge,
  onLabelClick,
  dim,
  isToday,
  children,
}: {
  label: string;
  subLabel?: string;
  badge?: ReactNode;
  onLabelClick?: () => void;
  dim?: boolean;
  isToday?: boolean;
  children: ReactNode;
}) {
  return (
    <div
      className={`relative flex flex-col border rounded-lg flex-1 min-w-0 transition-opacity ${isToday ? "border-base-content/40" : "border-base-300"} ${dim ? "opacity-40" : ""}`}
    >
      <div
        className={`flex items-center gap-2 px-3 py-2 border-b shrink-0 ${isToday ? "border-base-content/40" : "border-base-300"}`}
      >
        <button
          type="button"
          className={`font-libertinus-sans font-bold text-base flex-1 flex items-baseline bg-transparent border-none p-0 ${onLabelClick ? "cursor-pointer hover:text-base-content/70" : "cursor-default"}`}
          onClick={onLabelClick}
          disabled={!onLabelClick}
        >
          <span className="flex-1 text-center">{label}</span>
          {subLabel && (
            <span className="text-xs font-normal text-base-content/35">
              {subLabel}
            </span>
          )}
        </button>
        {badge}
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">{children}</div>
    </div>
  );
}

// ── Task edit modal ───────────────────────────────────────────────────────────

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

function TaskEditModal({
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
        <TagPicker
          label="Prefers"
          values={draft.prefers}
          options={offerOptions}
          onChange={(v) => setDraft((d) => ({ ...d, prefers: v }))}
        />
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

// ── Agenda column ─────────────────────────────────────────────────────────────

// ── Slot section ──────────────────────────────────────────────────────────────

function DroppableSlot({
  slot,
  phantom,
  isHighlighted,
  isExcluded,
  showEmpty,
  onAddTask,
  onHoverItem,
  onEditItem,
}: {
  slot: Slot;
  phantom: SlotItem | null;
  isHighlighted: boolean;
  isExcluded: boolean;
  showEmpty: boolean;
  onAddTask: (slotId: string, text: string) => void;
  onHoverItem: (id: ItemId | null) => void;
  onEditItem: (item: SlotItem) => void;
}) {
  const { setNodeRef } = useDroppable({ id: slot.id, disabled: isExcluded });
  registerSlotId(slot.id);
  const [adding, setAdding] = useState(false);
  const [draft, setDraft] = useState("");
  const hasTasks = slot.items.length > 0;
  const showFull = hasTasks || phantom != null;
  const glowClass = isHighlighted
    ? "ring-2 ring-blue-400 shadow-[0_0_10px_2px_rgba(96,165,250,0.45)]"
    : "";
  const excludedClass = isExcluded ? "opacity-20 pointer-events-none" : "";
  const add = (text: string) => onAddTask(slot.id, text);

  const slotContent = (
    <>
      <div
        className={
          showFull
            ? `font-libertinus-sans text-sm font-semibold ${slot.hidden ? "text-error" : "text-base-content"} pl-0 pr-2 pt-1 pb-1`
            : `font-libertinus-sans small-caps text-[10px] font-normal ${slot.hidden ? "text-error/40" : "text-base-content/35"} text-center px-2 py-0.5`
        }
      >
        {slot.label}
      </div>
      {showFull && (
        <SortableContext
          items={slot.items.map((i) => i.id)}
          strategy={verticalListSortingStrategy}
        >
          <div className="flex flex-col gap-1">
            {slot.items.map((item) => (
              <button
                key={item.id}
                type="button"
                className="w-full text-left bg-transparent border-none p-0"
                onMouseEnter={() => onHoverItem(item.id)}
                onMouseLeave={() => onHoverItem(null)}
                onClick={() => onEditItem(item)}
              >
                <SortableTaskItem
                  id={item.id}
                  text={item.text}
                  important={item.important}
                  appointment={item.appointment}
                  disabled={isExcluded}
                  error={!tryEvaluateRequires(item.requires, slot.offers)}
                />
              </button>
            ))}
            {phantom && <DropPlaceholder text={phantom.text} />}
            {adding ? (
              <AddTaskInput
                onAdd={add}
                onDone={(r) => {
                  setDraft(r);
                  setAdding(false);
                }}
                onEscape={(d) => {
                  setDraft(d);
                  setAdding(false);
                }}
                initialValue={draft}
              />
            ) : (
              showEmpty && (
                <button
                  type="button"
                  onClick={() => setAdding(true)}
                  className={`${INLAID_BOX} border-dashed ${INLAID_LABEL} py-px cursor-pointer select-none opacity-0 group-hover:opacity-100 transition-opacity hover:bg-base-300/60 hover:text-base-content/70 w-full`}
                >
                  +
                </button>
              )
            )}
          </div>
        </SortableContext>
      )}
      {!showFull && adding && (
        <div className="px-2 pb-1">
          <AddTaskInput
            onAdd={add}
            onDone={(r) => {
              setDraft(r);
              setAdding(false);
            }}
            onEscape={(d) => {
              setDraft(d);
              setAdding(false);
            }}
            initialValue={draft}
          />
        </div>
      )}
    </>
  );

  if (!showFull && !adding) {
    return (
      <button
        ref={setNodeRef}
        type="button"
        className={`group rounded-lg transition-colors w-full text-left ${glowClass} ${excludedClass} border border-base-300/70 hover:bg-base-300/60 bg-base-200/50 shadow-inner cursor-pointer`}
        onClick={() => setAdding(true)}
      >
        {slotContent}
      </button>
    );
  }

  return (
    <div
      ref={setNodeRef}
      className={`group rounded-lg transition-colors ${glowClass} ${excludedClass} ${showFull ? "bg-base-100" : "bg-base-100 border border-base-300/70"}`}
    >
      {slotContent}
    </div>
  );
}

// ── Day column ────────────────────────────────────────────────────────────────

function DayColumn({
  col,
  showEmpty,
  dragSourceSlotId,
  activeItem,
  onAddTask,
  onHoverItem,
  onEditItem,
  onEditDayTags,
}: {
  col: DayCol;
  showEmpty: boolean;
  dragSourceSlotId: string | null;
  activeItem: SlotItem | null;
  onAddTask: (slotId: string, text: string) => void;
  onHoverItem: (id: ItemId | null) => void;
  onEditItem: (item: SlotItem) => void;
  onEditDayTags: (col: DayCol) => void;
}) {
  const reqExpr = activeItem?.requires ?? null;
  const prefTags = activeItem?.prefers ?? [];
  const hasRequires = !!reqExpr?.trim();
  const hasConstraints = hasRequires || prefTags.length > 0;

  const visibleSlots = col.slots.filter(
    (s) => showEmpty || s.items.length > 0 || s.id === dragSourceSlotId,
  );

  return (
    <WeekDayColumn
      header={col.header}
      subHeader={col.subHeader}
      date={col.date}
      tags={col.customTags}
      appliedTags={col.appliedTags}
      layoutPinnedMismatch={col.layoutPinnedMismatch}
      onLabelClick={col.dayId !== null ? () => onEditDayTags(col) : undefined}
    >
      <div>
        {visibleSlots.map((slot, i) => {
          const phantom =
            activeItem &&
            slot.id === dragSourceSlotId &&
            !slot.items.some((it) => it.id === activeItem.id)
              ? activeItem
              : null;
          const hasTasks = slot.items.length > 0 || phantom != null;
          const prevSlot = i > 0 ? visibleSlots[i - 1] : null;
          const prevHasTasks = prevSlot
            ? prevSlot.items.length > 0 || prevSlot.id === dragSourceSlotId
            : false;
          const isDayTags = slot.id.startsWith("day_tags:");
          const mt =
            i === 0
              ? ""
              : isDayTags
                ? ""
                : hasTasks || prevHasTasks
                  ? "mt-3"
                  : "mt-1";
          const mb = isDayTags ? "mb-1" : "";
          const reqOk = tryEvaluateRequires(reqExpr, slot.offers);
          const prefOk = prefersMatch(slot.offers, prefTags);
          const isHighlighted =
            activeItem !== null &&
            hasConstraints &&
            (hasRequires ? reqOk : prefOk);
          const isExcluded =
            activeItem !== null &&
            hasRequires &&
            !reqOk &&
            slot.id !== dragSourceSlotId;
          return (
            <div key={slot.id} className={[mt, mb].filter(Boolean).join(" ")}>
              <DroppableSlot
                slot={slot}
                phantom={phantom}
                isHighlighted={isHighlighted}
                isExcluded={isExcluded}
                showEmpty={showEmpty}
                onAddTask={onAddTask}
                onHoverItem={onHoverItem}
                onEditItem={onEditItem}
              />
            </div>
          );
        })}
      </div>
    </WeekDayColumn>
  );
}

// ── Collision detection ───────────────────────────────────────────────────────
// Use pointerWithin to find the slot, then closestCenter within that slot for items.

const slotIds = new Set<SlotId>();
function registerSlotId(id: SlotId) {
  slotIds.add(id);
}

const collisionDetection: CollisionDetection = (args) => {
  // First: find which slot droppable the pointer is within
  const slotMatches = pointerWithin(args).filter(({ id }) =>
    slotIds.has(asSlotId(String(id))),
  );
  if (slotMatches.length > 0) {
    const slotId = asSlotId(String(getFirstCollision(slotMatches, "id")));
    // Within this slot, find the closest item
    const itemCandidates = args.droppableContainers.filter(
      (c) =>
        !slotIds.has(asSlotId(String(c.id))) &&
        pointerWithin({ ...args, droppableContainers: [c] }).length > 0,
    );
    if (itemCandidates.length > 0) {
      return closestCenter({ ...args, droppableContainers: itemCandidates });
    }
    return [{ id: slotId }];
  }
  return pointerWithin(args);
};

// ── Page ──────────────────────────────────────────────────────────────────────

export default function WeekColumnsPage() {
  const { startDate } = useParams<{ startDate: string }>();
  const [cols, _setCols] = useState<DayCol[]>([]);
  const [activeItem, _setActiveItem] = useState<SlotItem | null>(null);
  const activeItemRef = useRef<SlotItem | null>(null);
  const setActiveItem = (item: SlotItem | null) => {
    activeItemRef.current = item;
    _setActiveItem(item);
  };

  const [showEmpty, setShowEmpty] = useState(true);
  const [dragSourceSlotId, _setDragSourceSlotId] = useState<SlotId | null>(null);
  const dragSourceSlotIdRef = useRef<SlotId | null>(null);
  const setDragSourceSlotId = (id: SlotId | null) => {
    dragSourceSlotIdRef.current = id;
    _setDragSourceSlotId(id);
  };

  const [editingItem, setEditingItem] = useState<SlotItem | null>(null);
  const [editingDayCol, setEditingDayCol] = useState<DayCol | null>(null);
  const hoveredItemId = useRef<ItemId | null>(null);
  const colsRef = useRef<DayCol[]>([]);
  const pushRef = useRef<PlannerPush | null>(null);
  const pointerYRef = useRef<number>(0);
  const nextStartDateRef = useRef<string | null>(null);
  const qc = useQueryClient();

  // Keep colsRef in sync so drag handlers always have current state
  const setCols = (updater: DayCol[] | ((prev: DayCol[]) => DayCol[])) => {
    _setCols((prev) => {
      const next = typeof updater === "function" ? updater(prev) : updater;
      colsRef.current = next;
      return next;
    });
  };

  useEffect(() => {
    if (!startDate) return;
    const { push, leave } = joinPlannerChannel(startDate, (week) => {
      qc.setQueryData(["weeks", startDate], week);
      if (nextStartDateRef.current)
        qc.invalidateQueries({ queryKey: ["weeks", nextStartDateRef.current] });
    });
    pushRef.current = push;
    return () => {
      leave();
      pushRef.current = null;
    };
  }, [startDate]);

  useEffect(() => {
    const onPointerMove = (e: PointerEvent) => { pointerYRef.current = e.clientY; };
    window.addEventListener("pointermove", onPointerMove);
    return () => window.removeEventListener("pointermove", onPointerMove);
  }, []);

  useEffect(() => {
    const handler = (e: KeyboardEvent) => {
      if (
        e.key === "c" &&
        hoveredItemId.current &&
        !(e.target instanceof HTMLInputElement)
      ) {
        deleteTask(hoveredItemId.current);
      }
    };
    window.addEventListener("keydown", handler);
    return () => window.removeEventListener("keydown", handler);
  }, []);

  function saveDayTags(
    dayId: number,
    customTags: string[],
    implicit: string[],
    offers: string[],
  ) {
    const allTags = [...implicit, ...customTags];
    setCols((prev) =>
      prev.map((col) =>
        col.dayId === dayId
          ? { ...col, tags: allTags, dayOffers: offers }
          : col,
      ),
    );
    pushRef.current?.("update_day_tags", { day_id: dayId, tags: customTags });
    pushRef.current?.("update_day_offers", { day_id: dayId, offers });
  }

  function updateItem(updated: SlotItem) {
    setCols((prev) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((slot) => ({
          ...slot,
          items: slot.items.map((it) => (it.id === updated.id ? updated : it)),
        })),
      })),
    );
    pushRef.current?.("update_task", {
      task_id: updated.taskId,
      text: updated.text,
      satisfies: updated.satisfies,
      applies: updated.applies,
      requires: updated.requires,
      prefers: updated.prefers,
      important: updated.important ?? false,
      appointment: updated.appointment ?? false,
    });
  }

  function deleteTask(itemId: string) {
    const item = colsRef.current
      .flatMap((c) => c.slots.flatMap((s) => s.items))
      .find((it) => it.id === itemId);
    setCols((prev) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((slot) => ({
          ...slot,
          items: slot.items.filter((it) => it.id !== itemId),
        })),
      })),
    );
    if (item) pushRef.current?.("delete_task", { task_id: item.taskId });
  }

  function addTask(slotId: string, text: string) {
    const slot = colsRef.current
      .flatMap((c) => c.slots)
      .find((s) => s.id === slotId);
    const containerId = slot?.containerId ?? 0;
    const requires: string | null = slot?.offers.includes("day-tag")
      ? "day-tag"
      : null;
    // Optimistic update with a temporary id
    setCols((prev) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((s) => {
          if (s.id !== slotId) return s;
          const newItem: SlotItem = {
            id: asItemId(`tmp-${Date.now()}-${Math.random()}`),
            taskId: 0,
            containerId,
            text,
            satisfies: [],
            applies: [],
            requires,
            prefers: [],
          };
          return { ...s, items: [...s.items, newItem] };
        }),
      })),
    );
    if (containerId)
      pushRef.current?.("add_task", {
        container_id: containerId,
        text,
        requires,
      });
  }

  const {
    data: week,
    isLoading,
    isError,
  } = useQuery({
    queryKey: ["weeks", startDate],
    queryFn: () => {
      if (!startDate) throw new Error("startDate required");
      return fetchWeek(startDate);
    },
    enabled: !!startDate,
    staleTime: 0,
  });

  const { data: allWeeks } = useQuery({
    queryKey: ["weeks"],
    queryFn: fetchWeeks,
  });
  const { data: allTags = [] } = useQuery({
    queryKey: ["tags"],
    queryFn: fetchAllTags,
  });
  const sortedWeeks = [...(allWeeks ?? [])].sort((a, b) =>
    a.start_date.localeCompare(b.start_date),
  );
  const idx = sortedWeeks.findIndex((w) => w.start_date === startDate);
  const nextStartDate =
    idx !== -1 && idx < sortedWeeks.length - 1
      ? sortedWeeks[idx + 1].start_date
      : null;
  nextStartDateRef.current = nextStartDate;

  const { data: nextWeek } = useQuery({
    queryKey: ["weeks", nextStartDate],
    queryFn: () => {
      if (!nextStartDate) throw new Error("nextStartDate required");
      return fetchWeek(nextStartDate);
    },
    enabled: !!nextStartDate,
    staleTime: 0,
  });

  useEffect(() => {
    if (!week) return;
    setCols(buildCols(week, nextWeek, week.slot_registry ?? {}));
  }, [week, nextWeek]);

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 5 } }),
  );

  function findSlotForItem(itemId: ItemId): { col: DayCol; slot: Slot } | null {
    for (const col of cols) {
      for (const slot of col.slots) {
        if (slot.items.some((it) => it.id === itemId)) return { col, slot };
      }
    }
    return null;
  }

  function findSlotById(slotId: SlotId): { col: DayCol; slot: Slot } | null {
    for (const col of cols) {
      const slot = col.slots.find((s) => s.id === slotId);
      if (slot) return { col, slot };
    }
    return null;
  }

  function onDragStart({ active }: DragStartEvent) {
    const activeId = asItemId(String(active.id));
    const found = findSlotForItem(activeId);
    setActiveItem(found?.slot.items.find((it) => it.id === activeId) ?? null);
    setDragSourceSlotId(found?.slot.id ?? null);
  }

  function onDragOver({ active, over }: DragOverEvent) {
    if (!over) return;
    const activeId = asItemId(String(active.id));
    const overRawId = String(over.id);
    const origSrcSlotId = dragSourceSlotIdRef.current;

    const src = findSlotForItem(activeId);
    if (!src) return;

    // over.id is either a SlotId (droppable container) or an ItemId (sortable item)
    const dst =
      findSlotById(asSlotId(overRawId)) ??
      findSlotForItem(asItemId(overRawId));
    if (!dst) return;

    // Insert after over item if pointer is past the over item's midpoint.
    const isBelowOverItem =
      !!over.rect && pointerYRef.current > over.rect.top + over.rect.height / 2;

    if (src.slot.id === dst.slot.id) {
      // Within-slot repositioning — only needed after a cross-slot move.
      // Pure within-source-slot movement is handled by onDragEnd.
      if (src.slot.id === origSrcSlotId) return;

      const overId = asItemId(overRawId);
      const overIndex = src.slot.items.findIndex((it) => it.id === overId);
      if (overIndex < 0) return;
      const currentIndex = src.slot.items.findIndex((it) => it.id === activeId);
      if (currentIndex < 0) return;
      const newIndex = overIndex + (isBelowOverItem ? 1 : 0);
      const adjustedIndex = newIndex > currentIndex ? newIndex - 1 : newIndex;
      if (adjustedIndex === currentIndex) return;

      setCols((prev) =>
        prev.map((col) => ({
          ...col,
          slots: col.slots.map((slot) => {
            if (slot.id !== src.slot.id) return slot;
            return { ...slot, items: arrayMove(slot.items, currentIndex, adjustedIndex) };
          }),
        })),
      );
      return;
    }

    if (
      activeItemRef.current &&
      !tryEvaluateRequires(activeItemRef.current.requires, dst.slot.offers)
    )
      return;

    const item = src.slot.items.find((it) => it.id === activeId);
    if (!item) return;
    const overId = asItemId(overRawId);
    const overIndex = dst.slot.items.findIndex((it) => it.id === overId);
    const newIndex =
      overIndex >= 0 ? overIndex + (isBelowOverItem ? 1 : 0) : dst.slot.items.length;

    setCols((prev) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((slot) => {
          if (slot.id === src.slot.id)
            return { ...slot, items: slot.items.filter((it) => it.id !== activeId) };
          if (slot.id === dst.slot.id) {
            const next = slot.items.filter((it) => it.id !== activeId);
            next.splice(newIndex, 0, item);
            return { ...slot, items: next };
          }
          return slot;
        }),
      })),
    );
  }

  function onDragEnd({ active, over }: DragEndEvent) {
    const currentItem = activeItemRef.current;
    const srcSlotId = dragSourceSlotIdRef.current;
    setActiveItem(null);
    setDragSourceSlotId(null);

    const log = (msg: string) => {
      if (dndDebug()) pushRef.current?.("log", { msg });
    };

    if (!currentItem) {
      log("no currentItem");
      return;
    }
    const activeId = asItemId(String(active.id));
    const overId = over ? asItemId(String(over.id)) : null;

    // Find where the item actually is now (colsRef is always current)
    let finalSlot: Slot | null = null;
    let finalIdx = -1;
    for (const col of colsRef.current) {
      for (const slot of col.slots) {
        const idx = slot.items.findIndex((it) => it.id === activeId);
        if (idx !== -1) {
          finalSlot = slot;
          finalIdx = idx;
          break;
        }
      }
      if (finalSlot) break;
    }
    if (!finalSlot) {
      log(`item not found in colsRef: ${activeId}`);
      return;
    }
    if (!finalSlot.containerId) {
      log(`no containerId: ${finalSlot.id}`);
      return;
    }
    log(
      `finalSlot=${finalSlot.id} src=${srcSlotId} idx=${finalIdx} taskId=${currentItem.taskId}`,
    );

    if (finalSlot.id !== srcSlotId) {
      // Cross-slot: apply final position correction in case onDragOver didn't
      // fire for the last pointer movement before drop.
      let commitIdx = finalIdx;
      if (over && overId) {
        const overIdxAtEnd = finalSlot.items.findIndex((it) => it.id === overId);
        if (overIdxAtEnd >= 0 && over.rect) {
          const isBelowAtDrop = pointerYRef.current > over.rect.top + over.rect.height / 2;
          const targetIdx = overIdxAtEnd + (isBelowAtDrop ? 1 : 0);
          const adjusted = targetIdx > finalIdx ? targetIdx - 1 : targetIdx;
          if (adjusted !== finalIdx) {
            setCols((prev) =>
              prev.map((col) => ({
                ...col,
                slots: col.slots.map((slot) => {
                  if (slot.id !== finalSlot!.id) return slot;
                  return { ...slot, items: arrayMove(slot.items, finalIdx, adjusted) };
                }),
              })),
            );
            commitIdx = adjusted;
          }
        }
      }
      log(`cross-slot pos=${commitIdx + 1}`);
      pushRef.current?.("move_task", {
        task_id: currentItem.taskId,
        dst_container_id: finalSlot.containerId,
        position: commitIdx + 1,
      });
      return;
    }

    // Within-slot reorder — only possible if over is non-null
    if (!over) {
      log("within-slot drop with no over, skipping");
      return;
    }
    if (!tryEvaluateRequires(currentItem.requires, finalSlot.offers)) return;
    const overIdx = finalSlot.items.findIndex((it) => it.id === overId);
    const endIdx = finalSlot.items.length - 1;
    const newIdx = overIdx >= 0 ? overIdx : endIdx;
    if (newIdx === finalIdx) return;
    setCols((prev) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((slot) => {
          if (slot.id !== finalSlot.id) return slot;
          return { ...slot, items: arrayMove(slot.items, finalIdx, newIdx) };
        }),
      })),
    );
    log(`within-slot pos=${newIdx + 1}`);
    pushRef.current?.("move_task", {
      task_id: currentItem.taskId,
      dst_container_id: finalSlot.containerId,
      position: newIdx + 1,
    });
  }

  const inner = (
    <>
      <WeekLayout
        actions={
          <button
            type="button"
            onClick={() => setShowEmpty((v) => !v)}
            className={`cursor-pointer rounded p-1 transition-colors ${showEmpty ? "text-base-content/25 hover:text-base-content/50" : "text-base-content/70"}`}
            title={showEmpty ? "Hide empty slots" : "Show empty slots"}
          >
            {showEmpty ? <Eye size={14} /> : <EyeOff size={14} />}
          </button>
        }
      >
        <div className="flex h-full overflow-hidden gap-2 p-4">
          {isLoading && (
            <div className="text-base-content/40 text-sm">Loading…</div>
          )}
          {isError && (
            <div className="text-error text-sm">Failed to load week.</div>
          )}
          {cols.map((col) => (
            <DayColumn
              key={col.id}
              col={col}
              showEmpty={showEmpty}
              dragSourceSlotId={dragSourceSlotId}
              activeItem={activeItem}
              onAddTask={addTask}
              onHoverItem={(id) => {
                hoveredItemId.current = id;
              }}
              onEditItem={setEditingItem}
              onEditDayTags={setEditingDayCol}
            />
          ))}
        </div>
      </WeekLayout>
      <DragOverlay>
        {activeItem && (
          <TaskCard
            text={activeItem.text}
            important={activeItem.important}
            appointment={activeItem.appointment}
            ghost
          />
        )}
      </DragOverlay>
      {(() => {
        const slotOfferOptions = [
          ...new Set(
            cols
              .flatMap((col) => col.slots.flatMap((s) => s.offers))
              .filter((o) => o !== "*"),
          ),
        ].sort();
        const dayOfferOptions = [
          ...new Set(
            cols.flatMap((col) => col.dayOffers).filter((o) => o !== "*"),
          ),
        ].sort();
        const tagOptions = [
          ...new Set(
            cols.flatMap((col) =>
              col.slots.flatMap((s) => s.items.flatMap((i) => i.satisfies)),
            ),
          ),
        ].sort();
        return (
          <>
            {editingItem && (
              <TaskEditModal
                item={editingItem}
                onSave={(updated) => {
                  updateItem(updated);
                  setEditingItem(null);
                }}
                onClose={() => setEditingItem(null)}
                offerOptions={slotOfferOptions}
                tagOptions={tagOptions}
                allTagOptions={allTags}
              />
            )}
            {editingDayCol &&
              editingDayCol.dayId &&
              (() => {
                const dayId = editingDayCol.dayId;
                const dow =
                  week?.days.find((d) => d.id === dayId)?.day_of_week ?? 0;
                return (
                  <DayTagsModal
                    header={editingDayCol.header}
                    dow={dow}
                    tags={editingDayCol.tags}
                    offers={editingDayCol.dayOffers}
                    offerOptions={dayOfferOptions}
                    allTags={allTags}
                    onSave={(customTags, implicit, offers) => {
                      saveDayTags(dayId, customTags, implicit, offers);
                    }}
                    onClose={() => setEditingDayCol(null)}
                  />
                );
              })()}
          </>
        );
      })()}
    </>
  );

  return showEmpty ? (
    <DndContext
      sensors={sensors}
      collisionDetection={collisionDetection}
      onDragStart={onDragStart}
      onDragOver={onDragOver}
      onDragEnd={onDragEnd}
      onDragCancel={() => {
        setActiveItem(null);
        setDragSourceSlotId(null);
      }}
    >
      {inner}
    </DndContext>
  ) : (
    inner
  );
}
