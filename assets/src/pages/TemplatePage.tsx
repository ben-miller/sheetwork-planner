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
import { useCallback, useEffect, useRef, useState } from "react";
import { useParams } from "react-router-dom";
import { isoFromYMD } from "../lib/dateNav";
import { fetchAllTags, fetchAppSettings } from "../api/config";
import { joinPlannerChannel, type PlannerPush } from "../api/planner_channel";
import {
  createRoutine,
  fetchTemplate,
  fetchTemplateSnapshots,
  type RoutineRow,
  repositionRoutine,
} from "../api/template";
import { fetchWeek } from "../api/weeks";
import { DayTagsModal } from "../components/DayTagsModal";
import { useErrorAlert } from "../components/Modal";
import { RoutineEditModal } from "../components/RoutineEditModal";
import {
  AddTaskInput,
  INLAID_BOX,
  INLAID_LABEL,
  RoutineCard,
  SortableRoutineCard,
} from "../components/TaskDnd";
import { useDayStatus, WeekDayColumn } from "../components/WeekDayColumn";
import WeekLayout from "../components/WeekLayout";
import { IMPLICIT_DAY_TAGS } from "../lib/buildCols";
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

// ── YAML source block with inline tag annotations ─────────────────────────────

const TAG_LINE_RE = /^(\s*(?:only|except)):([ \t]*(?:\[([^\]]*)\]|(.*\S)))\s*$/;

function YamlBlock({ yaml, dayTags }: { yaml: string; dayTags: string[] }) {
  const lines = yaml.split("\n");
  return (
    <div className="font-mono text-[10px] leading-relaxed px-2 pb-2 text-base-content/60">
      {lines.map((line, i) => {
        const m = line.match(TAG_LINE_RE);
        if (!m) {
          return <div key={i} className="whitespace-pre">{line || "\u200b"}</div>;
        }
        const isOnly = m[1].trimStart() === "only";
        const prefix = m[1] + ":";   // e.g. "  only:"
        const rest = m[2];            // e.g. " [special, weekday]"
        const tags = (m[3] ?? m[4] ?? "")
          .split(",").map((t) => t.trim()).filter(Boolean);

        // Render `rest` with each tag name colored in-place
        const parts: React.ReactNode[] = [];
        let remaining = rest;
        tags.forEach((tag, ti) => {
          const idx = remaining.indexOf(tag);
          if (idx === -1) return;
          if (idx > 0) parts.push(remaining.slice(0, idx));
          const active = dayTags.includes(tag);
          const cls = isOnly
            ? (active ? "text-green-600" : "text-red-500")
            : (active ? "text-red-500" : "text-base-content/25");
          parts.push(<span key={ti} className={cls}>{tag}</span>);
          remaining = remaining.slice(idx + tag.length);
        });
        if (remaining) parts.push(remaining);

        return (
          <div key={i} className="whitespace-pre">
            {prefix}{parts}
          </div>
        );
      })}
    </div>
  );
}

// ── Main page ──────────────────────────────────────────────────────────────────

export default function TemplatePage() {
  const { year, month, day } = useParams<{ year: string; month: string; day: string }>();
  const startDate = isoFromYMD(year!, month!, day!);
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
  const [addingColumn, setAddingColumn] = useState<number | null>(null);
  const [editingRoutine, setEditingRoutine] = useState<RoutineRow | null>(null);
  const [editReadOnly, setEditReadOnly] = useState(false);
  const [activeId, setActiveId] = useState<number | null>(null);
  const { showError, errorModal } = useErrorAlert();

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
  }, []);

  const handleView = useCallback((routine: RoutineRow) => {
    setEditingRoutine(routine);
    setEditReadOnly(true);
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
    <WeekLayout>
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
                        {coreTask.yaml && <YamlBlock yaml={coreTask.yaml} dayTags={dayTags} />}
                      </RoutineCard>
                    )}
                    {columnRoutines.map((routine) => {
                      return (
                        <RoutineCard
                          key={routine.id}
                          name={routine.name}
                          visible={isVisible(routine, dayTags)}
                          draggable={false}
                          onClick={() => handleView(routine)}
                        >
                          {routine.yaml && <YamlBlock yaml={routine.yaml} dayTags={dayTags} />}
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
                        {coreTask.yaml && <YamlBlock yaml={coreTask.yaml} dayTags={dayTags} />}
                      </RoutineCard>
                    )}
                    <SortableContext
                      items={orderedIds}
                      strategy={verticalListSortingStrategy}
                    >
                      {orderedRoutines.map((routine) => {
                        return (
                          <SortableRoutineCard
                            key={routine.id}
                            id={routine.id}
                            name={routine.name}
                            visible={isVisible(routine, dayTags)}
                            onClick={() => handleEdit(routine)}
                          >
                            {routine.yaml && <YamlBlock yaml={routine.yaml} dayTags={dayTags} />}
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
          tags={editingDay.tags}
          allTags={allTags}
          implicit={IMPLICIT_DAY_TAGS[editingDay.day_of_week] ?? []}
          layout={editingDay.layout}
          onSave={(contextTags, layout) => {
            pushRef.current?.("update_day_tags", {
              day_id: editingDay.id,
              tags: contextTags,
              layout,
            });
            setEditingDay((prev) =>
              prev ? { ...prev, tags: contextTags, layout } : null,
            );
          }}
          onClose={() => setEditingDay(null)}
        />
      )}

      {editingRoutine && (
        <RoutineEditModal
          routine={editingRoutine}
          readOnly={editReadOnly}
          onClose={() => setEditingRoutine(null)}
          onSaved={() => queryClient.invalidateQueries({ queryKey: ["weeks", startDate] })}
          onDeleted={() => setEditingRoutine(null)}
        />
      )}
      {errorModal}
    </WeekLayout>
  );
}
