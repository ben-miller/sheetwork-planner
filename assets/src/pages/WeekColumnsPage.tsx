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
import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { fetchAllTags, fetchAppSettings } from "../api/config";
import {
  dndDebug,
  dndVerbose,
  logVerbose,
  joinPlannerChannel,
  type PlannerPush,
} from "../api/planner_channel";
import { fetchWeek, fetchWeeks } from "../api/weeks";
import { DayTagsModal } from "../components/DayTagsModal";
import { TaskEditModal } from "../components/TaskEditModal";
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
import { usePdfTimestamp } from "../hooks/usePdfTimestamp";
import { buildCols, IMPLICIT_DAY_TAGS, type DayCol, type Slot, type SlotItem } from "../lib/buildCols";
import { mondayOfIso, VIEW_ID_TO_SEGMENT, ymdFromIso } from "../lib/dateNav";
import { PLANNER_VIEWS } from "../lib/plannerViews";
import { tryEvaluateRequires } from "../lib/requiresExpr";
import {
  asItemId,
  asSlotId,
  type ItemId,
  type SlotId,
} from "../lib/dndProjection";

// ── Collision detection ───────────────────────────────────────────────────────
// Use pointerWithin to find the slot, then closestCenter within that slot for items.

const slotIds = new Set<SlotId>();
function registerSlotId(id: SlotId) {
  slotIds.add(id);
}

const collisionDetection: CollisionDetection = (args) => {
  const slotMatches = pointerWithin(args).filter(({ id }) =>
    slotIds.has(asSlotId(String(id))),
  );
  if (slotMatches.length > 0) {
    const slotId = asSlotId(String(getFirstCollision(slotMatches, "id")));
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

// ── DroppableSlot ─────────────────────────────────────────────────────────────

function DroppableSlot({
  slot,
  phantom,
  isHighlighted,
  isExcluded,
  onAddTask,
  onHoverItem,
  onEditItem,
}: {
  slot: Slot;
  phantom: SlotItem | null;
  isHighlighted: boolean;
  isExcluded: boolean;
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
                data-item-id={item.id}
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
              <button
                type="button"
                onClick={() => setAdding(true)}
                className={`${INLAID_BOX} border-dashed ${INLAID_LABEL} py-px cursor-pointer select-none opacity-0 group-hover:opacity-100 transition-opacity hover:bg-base-300/60 hover:text-base-content/70 w-full`}
              >
                +
              </button>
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

// ── DayColumn ─────────────────────────────────────────────────────────────────

function DayColumn({
  col,
  dragSourceSlotId,
  activeItem,
  onAddTask,
  onHoverItem,
  onEditItem,
  onEditDayTags,
}: {
  col: DayCol;
  dragSourceSlotId: string | null;
  activeItem: SlotItem | null;
  onAddTask: (slotId: string, text: string) => void;
  onHoverItem: (id: ItemId | null) => void;
  onEditItem: (item: SlotItem) => void;
  onEditDayTags: (col: DayCol) => void;
}) {
  const reqExpr = activeItem?.requires ?? null;
  const hasRequires = !!reqExpr?.trim();

  const visibleSlots = col.slots;

  return (
    <WeekDayColumn
      header={col.header}
      subHeader={col.subHeader}
      date={col.date}
      tags={col.customTags}
      appliedTags={col.appliedTags}
      layoutPinnedMismatch={col.layoutPinnedMismatch}
      hiddenGatingTags={col.hiddenGatingTags}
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
          const isHighlighted = activeItem !== null && hasRequires && reqOk;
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

// ── Page ──────────────────────────────────────────────────────────────────────

export default function WeekColumnsPage({ viewId, windowStart }: { viewId: string; windowStart: string }) {
  const navigate = useNavigate();
  // windowStart is the ISO date from the URL (may be any day).
  // dbWeekStart is the Monday of the DB week that contains it.
  const dbWeekStart = mondayOfIso(windowStart);
  const [cols, _setCols] = useState<DayCol[]>([]);
  const [activeItem, _setActiveItem] = useState<SlotItem | null>(null);
  const activeItemRef = useRef<SlotItem | null>(null);
  const setActiveItem = (item: SlotItem | null) => {
    activeItemRef.current = item;
    _setActiveItem(item);
  };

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
  const pointerXRef = useRef<number>(0);
  const pointerYRef = useRef<number>(0);
  const nextStartDateRef = useRef<string | null>(null);
  const qc = useQueryClient();
  const pdfTimestamp = usePdfTimestamp();

  const activeView = PLANNER_VIEWS.find((v) => v.id === viewId) ?? PLANNER_VIEWS[0];
  const layoutProps = activeView.getLayoutProps?.(windowStart) ?? {};

  const setActiveViewId = (id: string) => {
    const segment = VIEW_ID_TO_SEGMENT[id];
    if (!segment) return;
    const targetDate = segment === "week" ? mondayOfIso(windowStart) : windowStart;
    navigate(`/planner/${segment}/${ymdFromIso(targetDate)}`);
  };

  const { data: appSettings = {} } = useQuery({
    queryKey: ["app-settings"],
    queryFn: fetchAppSettings,
  });

  const pdfTomorrowOnly = !!activeView.getDateRange && appSettings["pdf_tomorrow_only"] === "true";
  const dateRange = (() => {
    if (pdfTomorrowOnly) {
      const d = new Date();
      d.setDate(d.getDate() + 1);
      const tomorrow = d.toLocaleDateString("en-CA");
      return { from: tomorrow, to: tomorrow };
    }
    return activeView.getDateRange?.(windowStart) ?? null;
  })();
  const rawPdfUrl = dateRange
    ? `/pdf/range?from=${dateRange.from}&to=${dateRange.to}&t=${pdfTimestamp}`
    : `/worksheets/weekly/week-${dbWeekStart}?t=${pdfTimestamp}`;
  const pdfSrc = rawPdfUrl && pdfTomorrowOnly
    ? (() => {
        const bg = getComputedStyle(document.documentElement).getPropertyValue("--color-base-100").trim();
        return `/pdfjs/viewer?file=${encodeURIComponent(rawPdfUrl)}&bg=${encodeURIComponent(bg)}`;
      })()
    : rawPdfUrl;

  // Keep colsRef in sync so drag handlers always have current state
  const setCols = (updater: DayCol[] | ((prev: DayCol[]) => DayCol[])) => {
    _setCols((prev) => {
      const next = typeof updater === "function" ? updater(prev) : updater;
      colsRef.current = next;
      return next;
    });
  };

  // nextCols — next week's day columns, mutable so drag handlers can move items into them
  const [nextCols, _setNextCols] = useState<DayCol[]>([]);
  const nextColsRef = useRef<DayCol[]>([]);
  const setNextCols = (updater: DayCol[] | ((prev: DayCol[]) => DayCol[])) => {
    _setNextCols((prev) => {
      const next = typeof updater === "function" ? updater(prev) : updater;
      nextColsRef.current = next;
      return next;
    });
  };

  useEffect(() => {
    const { push, leave } = joinPlannerChannel(dbWeekStart, (week) => {
      qc.setQueryData(["weeks", dbWeekStart], week);
      if (nextStartDateRef.current)
        qc.invalidateQueries({ queryKey: ["weeks", nextStartDateRef.current] });
    });
    pushRef.current = push;
    return () => {
      leave();
      pushRef.current = null;
    };
  }, [dbWeekStart]);

  useEffect(() => {
    const onPointerMove = (e: PointerEvent) => { pointerXRef.current = e.clientX; pointerYRef.current = e.clientY; };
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

  function saveDayTags(dayId: number, contextTags: string[], layout: "pinned" | "crammed" | null) {
    setCols((prev) =>
      prev.map((col) =>
        col.dayId === dayId ? { ...col, tags: contextTags, customTags: [...contextTags] } : col,
      ),
    );
    pushRef.current?.("update_day_tags", { day_id: dayId, tags: contextTags, layout });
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
      important: updated.important ?? false,
      appointment: updated.appointment ?? false,
    });
  }

  function deleteTask(itemId: string) {
    const allItems = [...colsRef.current, ...nextColsRef.current]
      .flatMap((c) => c.slots.flatMap((s) => s.items));
    const item = allItems.find((it) => it.id === itemId);
    const removeItem = (prev: DayCol[]) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((slot) => ({
          ...slot,
          items: slot.items.filter((it) => it.id !== itemId),
        })),
      }));
    setCols(removeItem);
    setNextCols(removeItem);
    if (item) pushRef.current?.("delete_task", { task_id: item.taskId });
    requestAnimationFrame(() => {
      const el = document.elementFromPoint(pointerXRef.current, pointerYRef.current);
      const btn = el?.closest("[data-item-id]");
      hoveredItemId.current = btn ? (btn.getAttribute("data-item-id") as ItemId) : null;
    });
  }

  function addTask(slotId: string, text: string) {
    const slot = [...colsRef.current, ...nextColsRef.current]
      .flatMap((c) => c.slots)
      .find((s) => s.id === slotId);
    const containerId = slot?.containerId ?? 0;
    const requires: string | null = slot?.offers.includes("day-tag")
      ? "day-tag"
      : null;
    const addToCol = (prev: DayCol[]) =>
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
          };
          return { ...s, items: [...s.items, newItem] };
        }),
      }));
    setCols(addToCol);
    setNextCols(addToCol);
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
    queryKey: ["weeks", dbWeekStart],
    queryFn: () => fetchWeek(dbWeekStart),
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
  const idx = sortedWeeks.findIndex((w) => w.start_date === dbWeekStart);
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
    const next = nextWeek
      ? buildCols(nextWeek, undefined, nextWeek.slot_registry ?? {}).filter((c) => c.dayId !== null)
      : [];
    setNextCols(next);
  }, [nextWeek]);

  useEffect(() => {
    if (!week) return;
    const next = buildCols(week, nextWeek, week.slot_registry ?? {});
    if (dndDebug()) {
      const lines = next.flatMap((col) =>
        col.slots.flatMap((slot) =>
          slot.items.map((it) => `  ${it.id}  "${it.text}"`),
        ),
      );
      console.log(`[cards]\n${lines.join("\n")}`);
    }
    setCols(next);
  }, [week, nextWeek]);

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 5 } }),
  );

  function findSlotForItem(itemId: ItemId): { col: DayCol; slot: Slot } | null {
    for (const col of [...colsRef.current, ...nextColsRef.current]) {
      for (const slot of col.slots) {
        if (slot.items.some((it) => it.id === itemId)) return { col, slot };
      }
    }
    return null;
  }

  function findSlotById(slotId: SlotId): { col: DayCol; slot: Slot } | null {
    for (const col of [...colsRef.current, ...nextColsRef.current]) {
      const slot = col.slots.find((s) => s.id === slotId);
      if (slot) return { col, slot };
    }
    return null;
  }

  function slotInNextCols(slotId: SlotId): boolean {
    return nextColsRef.current.some((col) => col.slots.some((s) => s.id === slotId));
  }

  function onDragStart({ active }: DragStartEvent) {
    const activeId = asItemId(String(active.id));
    const found = findSlotForItem(activeId);
    setActiveItem(found?.slot.items.find((it) => it.id === activeId) ?? null);
    setDragSourceSlotId(found?.slot.id ?? null);
    if (dndDebug()) console.log(`=== drag start: "${found?.slot.items.find((it) => it.id === activeId)?.text}" ===`);
  }

  function onDragOver({ active, over }: DragOverEvent) {
    if (!over) return;
    const activeId = asItemId(String(active.id));
    const overRawId = String(over.id);
    const origSrcSlotId = dragSourceSlotIdRef.current;

    const src = findSlotForItem(activeId);
    if (!src) { if (dndDebug()) console.log(`dragOver: src not found for ${activeId}`); return; }

    const dst =
      findSlotById(asSlotId(overRawId)) ?? findSlotForItem(asItemId(overRawId));
    if (!dst) { if (dndDebug()) console.log(`dragOver: dst not found for over=${overRawId}`); return; }

    const translated = active.rect.current.translated;
    const activeCenter = translated
      ? translated.top + translated.height / 2
      : pointerYRef.current;
    const isBelowOverItem =
      !!over.rect && activeCenter > over.rect.top + over.rect.height / 2;

    const overItemText = dst.slot.items.find((it) => it.id === overRawId)?.text ?? overRawId;
    if (dndVerbose()) logVerbose(`dragOver: active="${activeItemRef.current?.text}" over="${overItemText}" belowMid=${isBelowOverItem} activeCenter=${Math.round(activeCenter)} rectMid=${over.rect ? Math.round(over.rect.top + over.rect.height / 2) : null}`);

    const srcInNext = slotInNextCols(src.slot.id);

    if (src.slot.id === dst.slot.id) {
      if (src.slot.id === origSrcSlotId) return;
      const overId = asItemId(overRawId);
      const overIndex = src.slot.items.findIndex((it) => it.id === overId);
      if (overIndex < 0) return;
      const currentIndex = src.slot.items.findIndex((it) => it.id === activeId);
      if (currentIndex < 0) return;
      if (overIndex === currentIndex) return;

      if (dndVerbose()) logVerbose(`gap within-slot: "${activeItemRef.current?.text}" [${currentIndex}→${overIndex}] over="${src.slot.items[overIndex]?.text}"(${overIndex})`);
      const reorder = (prev: DayCol[]) =>
        prev.map((col) => ({
          ...col,
          slots: col.slots.map((slot) => {
            if (slot.id !== src.slot.id) return slot;
            return { ...slot, items: arrayMove(slot.items, currentIndex, overIndex) };
          }),
        }));
      if (srcInNext) setNextCols(reorder); else setCols(reorder);
      return;
    }

    if (activeItemRef.current && !tryEvaluateRequires(activeItemRef.current.requires, dst.slot.offers)) {
      if (dndVerbose()) logVerbose(`dragOver: requires="${activeItemRef.current.requires}" blocked by dst offers=${JSON.stringify(dst.slot.offers)}`);
      return;
    }

    const item = src.slot.items.find((it) => it.id === activeId);
    if (!item) return;
    const overId = asItemId(overRawId);
    const overIndex = dst.slot.items.findIndex((it) => it.id === overId);
    const newIndex = overIndex >= 0 ? overIndex : dst.slot.items.length;
    const dstInNext = slotInNextCols(dst.slot.id);

    if (dndVerbose()) logVerbose(`gap cross-slot: "${activeItemRef.current?.text}" ${src.slot.id}→${dst.slot.id}[${newIndex}] over="${dst.slot.items[overIndex]?.text ?? overRawId}"`);

    const removeFrom = (slotId: SlotId) => (prev: DayCol[]) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((slot) =>
          slot.id === slotId ? { ...slot, items: slot.items.filter((it) => it.id !== activeId) } : slot
        ),
      }));
    const addTo = (slotId: SlotId) => (prev: DayCol[]) =>
      prev.map((col) => ({
        ...col,
        slots: col.slots.map((slot) => {
          if (slot.id !== slotId) return slot;
          const next = slot.items.filter((it) => it.id !== activeId);
          next.splice(newIndex, 0, item);
          return { ...slot, items: next };
        }),
      }));

    if (!srcInNext && !dstInNext) {
      setCols((prev) => addTo(dst.slot.id)(removeFrom(src.slot.id)(prev)));
    } else if (!srcInNext && dstInNext) {
      setCols(removeFrom(src.slot.id));
      setNextCols(addTo(dst.slot.id));
    } else if (srcInNext && !dstInNext) {
      setNextCols(removeFrom(src.slot.id));
      setCols(addTo(dst.slot.id));
    } else {
      setNextCols((prev) => addTo(dst.slot.id)(removeFrom(src.slot.id)(prev)));
    }
  }

  function onDragEnd({ active, over }: DragEndEvent) {
    const currentItem = activeItemRef.current;
    const srcSlotId = dragSourceSlotIdRef.current;
    setActiveItem(null);
    setDragSourceSlotId(null);
    if (!currentItem) return;

    const activeId = asItemId(String(active.id));

    // onDragOver has already positioned the item correctly in cols/nextCols.
    // Just find where it ended up and commit.
    let finalSlot: Slot | null = null;
    let finalIdx = -1;
    outer: for (const col of [...colsRef.current, ...nextColsRef.current]) {
      for (const slot of col.slots) {
        const idx = slot.items.findIndex((it) => it.id === activeId);
        if (idx !== -1) { finalSlot = slot; finalIdx = idx; break outer; }
      }
    }
    if (!finalSlot?.containerId) return;

    if (finalSlot.id === srcSlotId &&
        !tryEvaluateRequires(currentItem.requires, finalSlot.offers)) return;

    // Within-slot origin-slot: onDragOver returned early (mutating cols here would
    // trigger a dnd-kit remeasure loop). finalIdx = original position. Use over.id
    // → arrayMove, which is exactly how dnd-kit computes its visual gap.
    let commitIdx = finalIdx;
    if (finalSlot.id === srcSlotId && over) {
      const overId = asItemId(String(over.id));
      const overIdx = finalSlot.items.findIndex((it) => it.id === overId);
      if (overIdx >= 0 && overIdx !== finalIdx) {
        commitIdx = overIdx;
        const reorder = (prev: DayCol[]) => prev.map((col) => ({
          ...col,
          slots: col.slots.map((slot) => {
            if (slot.id !== finalSlot!.id) return slot;
            return { ...slot, items: arrayMove(slot.items, finalIdx, overIdx) };
          }),
        }));
        if (slotInNextCols(finalSlot.id)) setNextCols(reorder); else setCols(reorder);
      }
    }

    if (dndDebug()) console.log(`drop: "${currentItem.text}" → slot=${finalSlot.id} idx=${commitIdx} crossSlot=${finalSlot.id !== srcSlotId}`);
    pushRef.current?.("move_task", {
      task_id: currentItem.taskId,
      dst_container_id: finalSlot.containerId,
      position: commitIdx + 1,
    });
  }

  const renderCol = (col: DayCol) => (
    <DayColumn
      key={col.id}
      col={col}
      dragSourceSlotId={dragSourceSlotId}
      activeItem={activeItem}
      onAddTask={addTask}
      onHoverItem={(id) => { hoveredItemId.current = id; }}
      onEditItem={setEditingItem}
      onEditDayTags={setEditingDayCol}
    />
  );

  const routableViews = PLANNER_VIEWS.filter((v) => VIEW_ID_TO_SEGMENT[v.id]);
  const viewPicker = routableViews.length > 1 ? (
    <select
      value={viewId}
      onChange={(e) => setActiveViewId(e.target.value)}
      className="select select-xs font-libertinus-sans text-base-content/60 border-base-content/20 focus:outline-none"
    >
      {routableViews.map((v) => (
        <option key={v.id} value={v.id}>{v.label}</option>
      ))}
    </select>
  ) : null;

  const inner = (
    <>
      <WeekLayout tabsPrefix={viewPicker} overrideTitle={layoutProps.overrideTitle} overrideTitleTarget={layoutProps.overrideTitleTarget} disableNav={layoutProps.disableNav}>
        <div className="flex h-full overflow-hidden gap-2 p-4">
          {isError && (
            <div className="text-error text-sm">Failed to load week.</div>
          )}
          {cols.length > 0 && activeView.render({ cols, nextCols, pdfSrc, weekStartDate: windowStart, renderCol })}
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
                allTagOptions={allTags}
              />
            )}
            {editingDayCol &&
              editingDayCol.dayId &&
              (() => {
                const dayId = editingDayCol.dayId;
                const editDay = week?.days.find((d) => d.id === dayId);
                return (
                  <DayTagsModal
                    header={editingDayCol.header}
                    tags={editingDayCol.tags}
                    allTags={allTags}
                    implicit={IMPLICIT_DAY_TAGS[editDay?.day_of_week ?? 0] ?? []}
                    errorTags={
                    (cols.find((c) => c.dayId === dayId) ?? nextCols.find((c) => c.dayId === dayId))
                      ?.hiddenGatingTags ?? []
                  }
                    layout={editDay?.layout ?? null}
                    onSave={(contextTags, layout) => {
                      saveDayTags(dayId, contextTags, layout);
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

  return (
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
  );
}
