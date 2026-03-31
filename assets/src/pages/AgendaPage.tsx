import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";
import { useParams } from "react-router-dom";
import { fetchAllTags } from "../api/config";
import { joinPlannerChannel, type PlannerPush } from "../api/planner_channel";
import { fetchWeek } from "../api/weeks";
import { DayTagsModal } from "../components/DayTagsModal";
import { IMPLICIT_DAY_TAGS } from "../lib/buildCols";
import { TaskCard } from "../components/TaskDnd";
import { WeekDayColumn } from "../components/WeekDayColumn";
import WeekLayout from "../components/WeekLayout";
import type { Day, Task, Week } from "../types";

const DAY_NAMES = [
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
  "Sunday",
];

// ── Day agenda column ─────────────────────────────────────────────────────────

function DayAgendaColumn({
  week,
  day,
  onEditDay,
}: {
  week: Week;
  day: Day;
  onEditDay: (day: Day) => void;
}) {
  const d = new Date(day.date + "T00:00:00");
  const subHeader = `${d.getMonth() + 1}/${d.getDate()}`;
  const header = DAY_NAMES[day.day_of_week - 1];

  const agendaItems = day.agenda_items;
  const slotRegistry = week.slot_registry;

  const insertionsByName = Object.fromEntries(
    day.insertions.map((ins) => [ins.name, ins]),
  );
  const visibleNames = new Set(day.slot_order);
  const slots = (day.full_slot_order ?? day.slot_order)
    .filter((name) => {
      if (!slotRegistry[name] || !insertionsByName[name]) return false;
      return visibleNames.has(name)
        ? !!insertionsByName[name].tasks.length
        : !!insertionsByName[name].tasks.length;
    })
    .map((name) => ({
      name,
      label: slotRegistry[name].label ?? name,
      tasks: insertionsByName[name].tasks,
      hidden: !visibleNames.has(name),
    }));

  return (
    <WeekDayColumn
      header={header}
      subHeader={subHeader}
      date={day.date}
      onLabelClick={() => onEditDay(day)}
    >
      <div>
        {agendaItems.length > 0 && (
          <div>
            <div className="font-libertinus text-sm leading-snug px-1 py-1 flex flex-wrap">
              {agendaItems.map((item, i) => (
                <span key={i} className="whitespace-nowrap">
                  {i > 0 && (
                    <span className="text-base-content/30 mx-1">·</span>
                  )}
                  <span
                    className={
                      item.bold ? "font-semibold" : "text-base-content/70"
                    }
                  >
                    {item.text}
                  </span>
                </span>
              ))}
            </div>
            <div className="border-b border-base-300 mx-1 mb-2" />
          </div>
        )}
        <div className="flex flex-col gap-3">
          {slots.map((slot) => (
            <div key={slot.name}>
              <div
                className={`font-libertinus-sans text-sm font-semibold ${slot.hidden ? "text-error" : "text-base-content"} pl-0 pr-2 pt-1 pb-1`}
              >
                {slot.label}
              </div>
              <div className="flex flex-col gap-1">
                {slot.tasks.map((task: Task) => (
                  <TaskCard
                    key={task.id}
                    text={task.text ?? ""}
                    important={task.important}
                    readOnly
                  />
                ))}
              </div>
            </div>
          ))}
        </div>
      </div>
    </WeekDayColumn>
  );
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function AgendaPage() {
  const { startDate } = useParams<{ startDate: string }>();
  const qc = useQueryClient();
  const pushRef = useRef<PlannerPush | null>(null);
  const [editingDay, setEditingDay] = useState<Day | null>(null);

  useEffect(() => {
    if (!startDate) return;
    const { push, leave } = joinPlannerChannel(startDate, (week) =>
      qc.setQueryData(["weeks", startDate], week),
    );
    pushRef.current = push;
    return () => {
      leave();
      pushRef.current = null;
    };
  }, [startDate, qc]);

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

  const { data: allTags = [] } = useQuery({
    queryKey: ["tags"],
    queryFn: fetchAllTags,
  });

  return (
    <WeekLayout>
      <div className="flex h-full overflow-hidden gap-2 p-4">
        {isLoading && (
          <div className="text-base-content/40 text-sm">Loading…</div>
        )}
        {isError && (
          <div className="text-error text-sm">Failed to load week.</div>
        )}
        {week &&
          week.days.map((day) => (
            <DayAgendaColumn
              key={day.id}
              week={week}
              day={day}
              onEditDay={setEditingDay}
            />
          ))}
      </div>
      {editingDay &&
        week &&
        (() => (
          <DayTagsModal
            header={DAY_NAMES[editingDay.day_of_week - 1]}
            dow={editingDay.day_of_week}
            tags={editingDay.tags}
            offers={editingDay.day_offers ?? []}
            offerOptions={[
              ...new Set(week.days.flatMap((d) => d.day_offers ?? [])),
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
        ))()}
    </WeekLayout>
  );
}
