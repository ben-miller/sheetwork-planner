import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";
import { useParams } from "react-router";
import { isoFromYMD } from "../lib/dateNav";
import { fetchAllTags, fetchAppSettings } from "../api/config";
import { joinPlannerChannel, type PlannerPush } from "../api/planner_channel";
import {
  fetchTemplate,
  fetchTemplateSnapshots,
  type RoutineRow,
} from "../api/template";
import { fetchWeek } from "../api/weeks";
import { DayTagsModal } from "../components/DayTagsModal";
import { Modal, useErrorAlert } from "../components/Modal";
import { RoutineEditModal } from "../components/RoutineEditModal";
import { StructureEditor } from "../components/StructureEditor";
import { RoutineCard } from "../components/TaskDnd";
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
  const [editingRoutine, setEditingRoutine] = useState<RoutineRow | null>(null);
  const [editReadOnly, setEditReadOnly] = useState(false);
  const [editingStructure, setEditingStructure] = useState(false);
  const { errorModal } = useErrorAlert();

  const handleEdit = (routine: RoutineRow) => {
    setEditingRoutine(routine);
    setEditReadOnly(false);
  };

  const handleView = (routine: RoutineRow) => {
    setEditingRoutine(routine);
    setEditReadOnly(true);
  };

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
      <div className="flex justify-end px-4 pt-2">
        <button
          type="button"
          onClick={() => setEditingStructure(true)}
          className="font-libertinus-sans text-sm px-3 py-1 rounded border border-base-300 hover:bg-base-200 transition-colors"
        >
          Edit Structure
        </button>
      </div>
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
            : routines;
          const onRoutineClick = isPastOrToday ? handleView : handleEdit;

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
              ) : (
                <>
                  {coreTask && (
                    <RoutineCard
                      name={coreTask.name}
                      visible={true}
                      draggable={false}
                      onClick={() => onRoutineClick(coreTask)}
                    >
                      {coreTask.yaml && <YamlBlock yaml={coreTask.yaml} dayTags={dayTags} />}
                    </RoutineCard>
                  )}
                  {columnRoutines.map((routine) => (
                    <RoutineCard
                      key={routine.id}
                      name={routine.name}
                      visible={isVisible(routine, dayTags)}
                      draggable={false}
                      onClick={() => onRoutineClick(routine)}
                    >
                      {routine.yaml && <YamlBlock yaml={routine.yaml} dayTags={dayTags} />}
                    </RoutineCard>
                  ))}
                </>
              )}
            </WeekDayColumn>
          );
        })}
      </div>

      {editingStructure && templateData && (
        <Modal header="Edit Structure" width="w-4xl max-w-4xl" onClose={() => setEditingStructure(false)}>
          <div className="h-[70vh]">
            <StructureEditor
              structureYaml={templateData.structure_yaml}
              onRequestClose={() => setEditingStructure(false)}
            />
          </div>
        </Modal>
      )}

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
