import {
  closestCenter,
  DndContext,
  type DragEndEvent,
  DragOverlay,
  type DragStartEvent,
  PointerSensor,
  useSensor,
  useSensors,
} from "@dnd-kit/core";
import {
  arrayMove,
  SortableContext,
  verticalListSortingStrategy,
} from "@dnd-kit/sortable";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Eye, EyeOff, ScanEye } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { useParams } from "react-router-dom";
import { fetchAllTags, fetchAppSettings } from "../api/config";
import { joinPlannerChannel, type PlannerPush } from "../api/planner_channel";
import {
  createRoutine,
  deleteRoutine,
  fetchTemplate,
  fetchTemplateSnapshots,
  type RoutineItem,
  type RoutineRow,
  repositionRoutine,
  updateRoutine,
} from "../api/template";
import { fetchWeek } from "../api/weeks";
import { DayTagsModal } from "../components/DayTagsModal";
import {
  Modal,
  useConfirm,
  useDiscardConfirm,
  useErrorAlert,
} from "../components/Modal";
import {
  AddTaskInput,
  INLAID_BOX,
  INLAID_LABEL,
  RoutineCard,
  SortableRoutineCard,
} from "../components/TaskDnd";
import { useDayStatus, WeekDayColumn } from "../components/WeekDayColumn";
import WeekLayout from "../components/WeekLayout";
import { computePastDates } from "../lib/templateDates";
import type { Day, Week } from "../types";

const DAY_NAMES = [
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
  "Sunday",
];
const DAY_TAGS: string[][] = [
  ["mon", "weekday"],
  ["tue", "weekday"],
  ["wed", "weekday"],
  ["thu", "weekday"],
  ["fri", "weekday"],
  ["sat", "weekend"],
  ["sun", "weekend"],
];

// ── Visibility filter ──────────────────────────────────────────────────────────

function isVisible(routine: RoutineRow, dayTags: string[]): boolean {
  const onlyOk =
    routine.only_tags.length === 0 ||
    routine.only_tags.every((t) => dayTags.includes(t));
  const exceptOk = routine.except_tags.every((t) => !dayTags.includes(t));
  return onlyOk && exceptOk;
}

// ── Item list rendering ────────────────────────────────────────────────────────

function itemVisible(item: RoutineItem, dayTags: string[]): boolean {
  const only = item.only_tags ?? [];
  const except = item.except_tags ?? [];
  const onlyOk = only.length === 0 || only.every((t) => dayTags.includes(t));
  const exceptOk = except.every((t) => !dayTags.includes(t));
  return onlyOk && exceptOk;
}

function ItemLine({
  item,
  dayTags,
  depth = 0,
  filtered = false,
}: {
  item: RoutineItem;
  dayTags: string[];
  depth?: number;
  filtered?: boolean;
}) {
  const bullet = depth === 0 ? "•" : "·";
  const indent = depth > 0 ? depth * 12 : 0;
  const visible = itemVisible(item, dayTags);

  if (filtered && !visible) return null;
  const only = item.only_tags ?? [];
  const except = item.except_tags ?? [];

  return (
    <>
      <div
        className={`flex items-baseline gap-1 leading-tight transition-opacity ${visible ? "" : "opacity-30"}`}
        style={{ paddingLeft: indent }}
      >
        <span className="shrink-0 text-base-content/30 text-xs">{bullet}</span>
        <span className="flex-1 min-w-0">
          {item.kind === "slot" ? (
            <span
              className={`font-libertinus text-xs${item.important ? " font-semibold" : ""}`}
            >
              [{item.slot_name}]
            </span>
          ) : item.kind === "separator" ? (
            <span className="font-libertinus text-xs">---</span>
          ) : (
            <span
              className={`font-libertinus text-xs${item.important ? " font-semibold" : ""}`}
            >
              {item.text ?? ""}
            </span>
          )}
        </span>
        {(() => {
          const activeTags = visible
            ? only.filter((t) => dayTags.includes(t)) // only tags present → confirming inclusion
            : only.filter((t) => !dayTags.includes(t)); // only tags absent → causing exclusion
          const activeExcept = except.filter((t) => dayTags.includes(t)); // except tags present → causing exclusion
          if (activeTags.length === 0 && activeExcept.length === 0) return null;
          return (
            <span className="flex gap-0.5 shrink-0 flex-wrap justify-end">
              {activeTags.map((t) => (
                <span
                  key={t}
                  className="font-mono text-[9px] px-1 rounded bg-green-100 text-green-700"
                >
                  {t}
                </span>
              ))}
              {activeExcept.map((t) => (
                <span
                  key={t}
                  className="font-mono text-[9px] px-1 rounded bg-red-100 text-red-700"
                >
                  {t}
                </span>
              ))}
            </span>
          );
        })()}
      </div>
      {item.children?.map((child, i) => (
        <ItemLine
          key={i}
          item={child}
          dayTags={dayTags}
          depth={depth + 1}
          filtered={filtered}
        />
      ))}
    </>
  );
}

// ── Routine item list (shared between draggable + core habits cards) ───────────

function RoutineItems({
  routine,
  dayTags,
  itemsMode,
}: {
  routine: RoutineRow;
  dayTags: string[];
  itemsMode: "hidden" | "filtered" | "all";
}) {
  if (itemsMode === "hidden" || routine.items.length === 0) return null;
  return (
    <div className="px-2 pb-1.5 flex flex-col gap-0.5">
      {routine.items.map((item, i) => (
        <ItemLine
          key={i}
          item={item}
          dayTags={dayTags}
          filtered={itemsMode === "filtered"}
        />
      ))}
    </div>
  );
}

// ── Main page ──────────────────────────────────────────────────────────────────

export default function TemplatePage() {
  const { startDate } = useParams<{ startDate: string }>();
  const queryClient = useQueryClient();
  const pushRef = useRef<PlannerPush | null>(null);

  useEffect(() => {
    if (!startDate) return;
    const { push, leave } = joinPlannerChannel(startDate, (week) =>
      queryClient.setQueryData(["weeks", startDate], week),
    );
    pushRef.current = push;
    return () => {
      leave();
      pushRef.current = null;
    };
  }, [startDate, queryClient]);

  const { data: week } = useQuery<Week>({
    queryKey: ["weeks", startDate],
    queryFn: () => {
      if (!startDate) throw new Error("startDate required");
      return fetchWeek(startDate);
    },
    enabled: !!startDate,
  });

  const { data: allTags = [] } = useQuery({
    queryKey: ["tags"],
    queryFn: fetchAllTags,
  });
  const { data: appSettings = {} } = useQuery({
    queryKey: ["app-settings"],
    queryFn: fetchAppSettings,
  });

  const { data: templateData, isLoading } = useQuery({
    queryKey: ["template"],
    queryFn: fetchTemplate,
  });
  const routines = templateData?.routines ?? [];
  const coreTask = templateData?.core_task ?? null;

  const [editingDay, setEditingDay] = useState<Day | null>(null);
  const [localOrder, setLocalOrder] = useState<number[] | null>(null);
  const [itemsMode, setItemsMode] = useState<"hidden" | "filtered" | "all">(
    "hidden",
  );
  const [addingColumn, setAddingColumn] = useState<number | null>(null);
  const [editingRoutine, setEditingRoutine] = useState<RoutineRow | null>(null);
  const [editReadOnly, setEditReadOnly] = useState(false);
  const [editYaml, setEditYaml] = useState("");
  const [initialYaml, setInitialYaml] = useState("");
  const [saveError, setSaveError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [activeId, setActiveId] = useState<number | null>(null);
  const { confirm, modal: confirmModal } = useConfirm();
  const { showError, errorModal } = useErrorAlert();
  const closeRoutineEditor = () => setEditingRoutine(null);
  const { prompt: promptDiscard, modal: discardModal } =
    useDiscardConfirm(closeRoutineEditor);
  const handleRoutineClose = () => {
    if (!editReadOnly && editYaml !== initialYaml) promptDiscard();
    else closeRoutineEditor();
  };

  const orderedIds = localOrder ?? routines.map((r) => r.id);
  const routineMap = Object.fromEntries(routines.map((r) => [r.id, r]));
  const orderedRoutines = orderedIds
    .map((id) => routineMap[id])
    .filter(Boolean);

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 5 } }),
  );

  const handleDragStart = useCallback((e: DragStartEvent) => {
    setActiveId(e.active.id as number);
  }, []);

  const handleDragEnd = useCallback(
    async (e: DragEndEvent) => {
      setActiveId(null);
      const { active, over } = e;
      if (!over || active.id === over.id) return;

      const oldIndex = orderedIds.indexOf(active.id as number);
      const newIndex = orderedIds.indexOf(over.id as number);
      if (oldIndex === -1 || newIndex === -1) return;

      const newOrder = arrayMove(orderedIds, oldIndex, newIndex);
      setLocalOrder(newOrder);

      try {
        await repositionRoutine(active.id as number, newIndex + 1);
        await queryClient.invalidateQueries({ queryKey: ["template"] });
        await queryClient.invalidateQueries({ queryKey: ["weeks", startDate] });
      } catch {
        setLocalOrder(null);
      }
    },
    [orderedIds, queryClient, startDate],
  );

  const handleEdit = useCallback((routine: RoutineRow) => {
    setEditingRoutine(routine);
    setEditReadOnly(false);
    setEditYaml(routine.yaml);
    setInitialYaml(routine.yaml);
    setSaveError(null);
  }, []);

  const handleView = useCallback((routine: RoutineRow) => {
    setEditingRoutine(routine);
    setEditReadOnly(true);
    setEditYaml(routine.yaml ?? "");
    setSaveError(null);
  }, []);

  const handleCreate = useCallback(
    async (name: string) => {
      setAddingColumn(null);
      try {
        const newRoutine = await createRoutine(name);
        queryClient.setQueryData(
          ["template"],
          (
            old:
              | { routines: RoutineRow[]; core_task: RoutineRow | null }
              | undefined,
          ) =>
            old ? { ...old, routines: [...old.routines, newRoutine] } : old,
        );
        handleEdit(newRoutine);
      } catch (err) {
        showError(
          err instanceof Error ? err.message : "Failed to create routine",
        );
      }
    },
    [queryClient, handleEdit],
  );

  const handleSave = useCallback(async () => {
    if (!editingRoutine) return;
    setSaving(true);
    setSaveError(null);
    try {
      const updated = await updateRoutine(editingRoutine.id, editYaml);
      queryClient.setQueryData(
        ["template"],
        (
          old:
            | { routines: RoutineRow[]; core_task: RoutineRow | null }
            | undefined,
        ) => {
          if (!old) return old;
          if (updated.id === old.core_task?.id) {
            return { ...old, core_task: updated };
          }
          return {
            ...old,
            routines: old.routines.map((r) =>
              r.id === updated.id ? updated : r,
            ),
          };
        },
      );
      await queryClient.invalidateQueries({ queryKey: ["weeks", startDate] });
      setEditingRoutine(null);
    } catch (err) {
      setSaveError(err instanceof Error ? err.message : "Save failed");
    } finally {
      setSaving(false);
    }
  }, [editingRoutine, editYaml, queryClient]);

  const ITEMS_MODE_CYCLE = {
    hidden: "filtered",
    filtered: "all",
    all: "hidden",
  } as const;
  const ITEMS_MODE_TITLE = {
    hidden: "Show filtered items",
    filtered: "Show all items",
    all: "Hide items",
  };
  const ITEMS_MODE_ICON = {
    hidden: <EyeOff size={16} />,
    filtered: <ScanEye size={16} />,
    all: <Eye size={16} />,
  };

  const actions = (
    <button
      type="button"
      className="p-1 rounded hover:bg-base-content/10 transition-colors text-base-content/50 hover:text-base-content"
      onClick={() => setItemsMode((m) => ITEMS_MODE_CYCLE[m])}
      title={ITEMS_MODE_TITLE[itemsMode]}
    >
      {ITEMS_MODE_ICON[itemsMode]}
    </button>
  );

  // Build day columns using week days for dates
  const days = week?.days ?? [];
  const today = new Date().toLocaleDateString("en-CA");
  const freezeToday = appSettings["routine_freeze_today"] === "true";
  const pastDates = computePastDates(days, today, freezeToday);

  const { data: snapshots = {} } = useQuery({
    queryKey: ["template-snapshots", pastDates],
    queryFn: () => fetchTemplateSnapshots(pastDates),
    enabled: pastDates.length > 0,
  });

  return (
    <WeekLayout actions={actions}>
      <DndContext
        sensors={sensors}
        collisionDetection={closestCenter}
        onDragStart={handleDragStart}
        onDragEnd={handleDragEnd}
      >
        <div className="flex h-full overflow-hidden gap-2 p-4">
          {DAY_NAMES.map((dayName, i) => {
            const day = days[i];
            const subHeader = day
              ? (() => {
                  const d = new Date(day.date + "T00:00:00");
                  return `${d.getMonth() + 1}/${d.getDate()}`;
                })()
              : "";
            const dayTags = day ? day.tags : DAY_TAGS[i];
            // eslint-disable-next-line react-hooks/rules-of-hooks
            const { isPast, isToday } = useDayStatus(day?.date);
            const isPastOrToday = isPast || (freezeToday && isToday);
            const columnRoutines = isPastOrToday
              ? (snapshots[day?.date ?? ""] ?? routines)
              : orderedRoutines;

            return (
              <WeekDayColumn
                key={dayName}
                header={dayName}
                subHeader={subHeader}
                date={day?.date}
                dimmed={isPastOrToday}
                onLabelClick={day ? () => setEditingDay(day) : undefined}
              >
                {isLoading ? (
                  <div className="font-libertinus text-sm text-base-content/30 text-center mt-4">
                    Loading…
                  </div>
                ) : isPastOrToday ? (
                  <>
                    {coreTask && (
                      <RoutineCard
                        name={coreTask.name}
                        visible={true}
                        draggable={false}
                        onClick={() => handleView(coreTask)}
                      >
                        <RoutineItems
                          routine={coreTask}
                          dayTags={dayTags}
                          itemsMode={itemsMode === "all" ? "all" : "hidden"}
                        />
                      </RoutineCard>
                    )}
                    {columnRoutines.map((routine) => {
                      if (
                        itemsMode === "filtered" &&
                        !isVisible(routine, dayTags)
                      )
                        return null;
                      return (
                        <RoutineCard
                          key={routine.id}
                          name={routine.name}
                          visible={isVisible(routine, dayTags)}
                          draggable={false}
                          onClick={() => handleView(routine)}
                        >
                          <RoutineItems
                            routine={routine}
                            dayTags={dayTags}
                            itemsMode={itemsMode}
                          />
                        </RoutineCard>
                      );
                    })}
                  </>
                ) : (
                  <>
                    {coreTask && (
                      <RoutineCard
                        name={coreTask.name}
                        visible={true}
                        draggable={false}
                        onClick={() => handleEdit(coreTask)}
                      >
                        <RoutineItems
                          routine={coreTask}
                          dayTags={dayTags}
                          itemsMode={itemsMode === "all" ? "all" : "hidden"}
                        />
                      </RoutineCard>
                    )}
                    <SortableContext
                      items={orderedIds}
                      strategy={verticalListSortingStrategy}
                    >
                      {orderedRoutines.map((routine) => {
                        if (
                          itemsMode === "filtered" &&
                          !isVisible(routine, dayTags)
                        )
                          return null;
                        return (
                          <SortableRoutineCard
                            key={routine.id}
                            id={routine.id}
                            name={routine.name}
                            visible={isVisible(routine, dayTags)}
                            onClick={() => handleEdit(routine)}
                          >
                            <RoutineItems
                              routine={routine}
                              dayTags={dayTags}
                              itemsMode={itemsMode}
                            />
                          </SortableRoutineCard>
                        );
                      })}
                    </SortableContext>
                    {addingColumn === i ? (
                      <AddTaskInput
                        onAdd={handleCreate}
                        onDone={() => setAddingColumn(null)}
                        onEscape={() => setAddingColumn(null)}
                        initialValue=""
                        placeholder="New routine…"
                      />
                    ) : (
                      <button
                        type="button"
                        onClick={() => setAddingColumn(i)}
                        className={`${INLAID_BOX} border-dashed ${INLAID_LABEL} py-px cursor-pointer select-none opacity-0 group-hover:opacity-100 transition-opacity hover:bg-base-300/60 hover:text-base-content/70 w-full`}
                      >
                        +
                      </button>
                    )}
                  </>
                )}
              </WeekDayColumn>
            );
          })}
        </div>

        <DragOverlay>
          {activeId != null && routineMap[activeId] ? (
            <RoutineCard
              name={routineMap[activeId].name}
              visible={true}
              draggable
            />
          ) : null}
        </DragOverlay>
      </DndContext>

      {editingDay && (
        <DayTagsModal
          header={DAY_NAMES[editingDay.day_of_week - 1]}
          dow={editingDay.day_of_week}
          tags={editingDay.tags}
          offers={editingDay.day_offers ?? []}
          offerOptions={[
            ...new Set((week?.days ?? []).flatMap((d) => d.day_offers ?? [])),
          ].sort()}
          allTags={allTags}
          onSave={(customTags, implicit, offers) => {
            pushRef.current?.("update_day_tags", {
              day_id: editingDay.id,
              tags: customTags,
            });
            pushRef.current?.("update_day_offers", {
              day_id: editingDay.id,
              offers,
            });
            setEditingDay((prev) =>
              prev
                ? {
                    ...prev,
                    tags: [...implicit, ...customTags],
                    day_offers: offers,
                  }
                : null,
            );
          }}
          onClose={() => setEditingDay(null)}
        />
      )}

      {editingRoutine && (
        <Modal
          header={editingRoutine.name}
          width="w-2xl max-w-2xl"
          onClose={handleRoutineClose}
        >
          <textarea
            className={`font-mono text-xs w-full rounded border border-base-300 p-2 resize-none focus:outline-none ${editReadOnly ? "bg-base-200/50 text-base-content/60 cursor-default focus:border-base-300" : "bg-base-200 focus:border-base-content/40"}`}
            rows={20}
            value={editYaml}
            onChange={
              editReadOnly ? undefined : (e) => setEditYaml(e.target.value)
            }
            readOnly={editReadOnly}
            spellCheck={false}
          />
          {saveError && (
            <div className="font-libertinus text-sm text-error bg-error/10 rounded px-2 py-1">
              {saveError}
            </div>
          )}
          {editReadOnly ? (
            <div className="flex justify-end">
              <button
                type="button"
                className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 hover:bg-base-200 transition-colors"
                onClick={() => setEditingRoutine(null)}
              >
                Close
              </button>
            </div>
          ) : (
            <div className="flex justify-between gap-2">
              <button
                type="button"
                className="font-libertinus-sans px-3 py-1 text-sm rounded border border-error/40 text-error hover:bg-error/10 transition-colors"
                onClick={() => {
                  const r = editingRoutine;
                  confirm(async () => {
                    await deleteRoutine(r!.id);
                    queryClient.setQueryData(
                      ["template"],
                      (
                        old:
                          | {
                              routines: RoutineRow[];
                              core_task: RoutineRow | null;
                            }
                          | undefined,
                      ) =>
                        old
                          ? {
                              ...old,
                              routines: old.routines.filter(
                                (rt) => rt.id !== r!.id,
                              ),
                            }
                          : old,
                    );
                    setEditingRoutine(null);
                  });
                }}
              >
                Delete
              </button>
              <div className="flex gap-2">
                <button
                  type="button"
                  className="font-libertinus-sans px-3 py-1 text-sm rounded border border-base-300 hover:bg-base-200 transition-colors"
                  onClick={handleRoutineClose}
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
      )}
      {confirmModal}
      {errorModal}
      {discardModal}
    </WeekLayout>
  );
}
