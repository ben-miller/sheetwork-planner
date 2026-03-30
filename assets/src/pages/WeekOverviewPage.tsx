import { useQuery } from "@tanstack/react-query";
import { useParams } from "react-router-dom";
import { fetchWeek } from "../api/weeks";
import WeekLayout from "../components/WeekLayout";
import type { Day, SlotTypeCfg, Task, Week, WeekSlot } from "../types";

// ── Helpers ───────────────────────────────────────────────────────────────────

function parseTarget(target: string | number | undefined): {
  min: number | null;
  max: number | null;
} {
  if (target == null) return { min: null, max: null };
  if (typeof target === "number") return { min: target, max: null };
  const parts = target.split("-");
  return parts.length === 2
    ? { min: parseInt(parts[0], 10), max: parseInt(parts[1], 10) }
    : { min: parseInt(parts[0], 10), max: null };
}

function label(
  slotType: string,
  slotTypes: Record<string, SlotTypeCfg>,
): string {
  return slotTypes[slotType]?.label ?? slotType;
}

const DAY_ABBREVS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

function sorted<T extends { order_key: string }>(items: T[]): T[] {
  return [...items].sort((a, b) => a.order_key.localeCompare(b.order_key));
}

// ── Shared components ─────────────────────────────────────────────────────────

function SectionHeader({
  title,
  badge,
}: {
  title: string;
  badge?: React.ReactNode;
}) {
  return (
    <div className="flex items-center gap-2 mb-2">
      <h2 className="text-xs font-bold uppercase tracking-wider text-base-content/40">
        {title}
      </h2>
      {badge}
    </div>
  );
}

function TaskList({ tasks }: { tasks: Task[] }) {
  return (
    <ul className="space-y-0.5">
      {sorted(tasks).map((task) => (
        <li key={task.id} className="text-sm">
          <div className="flex items-baseline gap-1.5">
            <span className="text-base-content/25 shrink-0">·</span>
            <span className={task.important ? "font-semibold" : ""}>
              {task.text}
            </span>
            {task.satisfies?.length > 0 && (
              <span className="inline-flex flex-wrap gap-1">
                {task.satisfies.map((t) => (
                  <span
                    key={t}
                    className="badge badge-xs badge-ghost font-mono"
                  >
                    {t}
                  </span>
                ))}
              </span>
            )}
          </div>
          {task.children?.length > 0 && (
            <ul className="ml-4 mt-0.5 space-y-0.5">
              {sorted(task.children).map((child) => (
                <li
                  key={child.id}
                  className="text-sm flex items-baseline gap-1.5"
                >
                  <span className="text-base-content/25 shrink-0">·</span>
                  <span className={child.important ? "font-semibold" : ""}>
                    {child.text}
                  </span>
                </li>
              ))}
            </ul>
          )}
        </li>
      ))}
    </ul>
  );
}

// ── Slot card ─────────────────────────────────────────────────────────────────

function FulfillmentBadge({
  slot,
  slotTypes,
  scheduledCounts,
}: {
  slot: WeekSlot;
  slotTypes: Record<string, SlotTypeCfg>;
  scheduledCounts: Record<string, number>;
}) {
  const cfg = slotTypes[slot.slot_type] ?? {};
  const count = scheduledCounts[slot.slot_type] ?? 0;
  const { min, max } = parseTarget(cfg.target);
  if (min == null) return null;
  if (count < min)
    return <span className="badge badge-sm badge-warning">-{min - count}</span>;
  if (max != null && count > max)
    return <span className="badge badge-sm badge-warning">+{count - max}</span>;
  return <span className="badge badge-sm badge-success">✓</span>;
}

function SlotCard({
  slot,
  slotTypes,
  scheduledCounts,
  scheduledItems,
}: {
  slot: WeekSlot;
  slotTypes: Record<string, SlotTypeCfg>;
  scheduledCounts: Record<string, number>;
  scheduledItems: Record<string, Task[]>;
}) {
  const tasks =
    slot.tasks.length > 0 ? slot.tasks : (scheduledItems[slot.slot_type] ?? []);
  return (
    <div className="border border-base-300 rounded-lg p-3 flex flex-col gap-2">
      <div className="flex items-center justify-between gap-2">
        <span className="font-medium text-sm">
          {label(slot.slot_type, slotTypes)}
        </span>
        <FulfillmentBadge
          slot={slot}
          slotTypes={slotTypes}
          scheduledCounts={scheduledCounts}
        />
      </div>
      {tasks.length === 0 ? (
        <div className="text-xs text-base-content/30 italic">empty</div>
      ) : (
        <TaskList tasks={tasks} />
      )}
    </div>
  );
}

// ── Inbox ─────────────────────────────────────────────────────────────────────

function InboxPanel({
  inbox,
  slotTypes,
}: {
  inbox: WeekSlot;
  slotTypes: Record<string, SlotTypeCfg>;
}) {
  const tasks = inbox.tasks;
  const grouped = tasks.reduce<Record<string, Task[]>>((acc, t) => {
    const key = t.short_name ?? "inbox";
    (acc[key] ??= []).push(t);
    return acc;
  }, {});
  const sections = Object.entries(grouped).sort(([a], [b]) =>
    (a === "inbox" ? "" : a).localeCompare(b === "inbox" ? "" : b),
  );

  return (
    <div className="border border-base-300 rounded-lg p-4 flex-1">
      <div className="flex items-center gap-2 mb-3">
        <span className="font-medium text-sm">Inbox</span>
        {tasks.length > 0 && (
          <span className="badge badge-sm badge-warning">+{tasks.length}</span>
        )}
      </div>
      {tasks.length === 0 ? (
        <div className="text-sm text-base-content/30 italic">empty</div>
      ) : (
        <div className="space-y-3">
          {sections.map(([section, sectionTasks]) => (
            <div key={section}>
              {section !== "inbox" && (
                <div className="text-xs font-semibold uppercase tracking-wider text-base-content/40 mb-1.5">
                  {label(section, slotTypes)}
                </div>
              )}
              <TaskList tasks={sectionTasks} />
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

// ── Week slots panel ──────────────────────────────────────────────────────────

function WeekSlotsPanel({ week }: { week: Week }) {
  const slotTypes = week.slot_targets ?? {};
  const byType = Object.fromEntries(
    week.week_slots.map((s) => [s.slot_type, s]),
  );
  const inbox = byType["inbox"];

  const allWeek = Object.entries(slotTypes)
    .filter(([name, cfg]) => cfg.scope === "week" && name !== "inbox")
    .map(([name, cfg], i) => ({
      slot:
        byType[name] ??
        ({
          id: -i,
          slot_type: name,
          position: i,
          tasks: [],
        } as unknown as WeekSlot),
      cfg,
    }));

  const isVisible = ({ slot, cfg }: { slot: WeekSlot; cfg: SlotTypeCfg }) => {
    const count = week.scheduled_counts[slot.slot_type] ?? 0;
    const { min } = parseTarget(cfg.target);
    const tasks =
      slot.tasks.length > 0
        ? slot.tasks
        : (week.scheduled_items[slot.slot_type] ?? []);
    return tasks.length > 0 || count > 0 || (min != null && min > 0);
  };

  const importantSlots = allWeek.filter((e) => e.cfg.important && isVisible(e));
  const regularSlots = allWeek.filter((e) => !e.cfg.important && isVisible(e));

  const appointments = week.appointment_items;
  const untagged = week.untagged_items;

  return (
    <div className="space-y-5 mb-6">
      {/* Inbox + untagged row */}
      {(inbox || untagged.length > 0) && (
        <div className="flex gap-3 items-stretch">
          {inbox && <InboxPanel inbox={inbox} slotTypes={slotTypes} />}
          {untagged.length > 0 && (
            <div className="border border-base-300 rounded-lg p-4 flex-1">
              <div className="flex items-center gap-2 mb-3">
                <span className="font-medium text-sm">Un-tagged</span>
                <span className="badge badge-sm badge-warning">
                  +{untagged.length}
                </span>
              </div>
              <TaskList tasks={untagged} />
            </div>
          )}
        </div>
      )}

      {/* Appointments */}
      {appointments.length > 0 && (
        <div>
          <SectionHeader
            title="Appointments"
            badge={
              <span className="badge badge-sm badge-ghost">
                {appointments.length}
              </span>
            }
          />
          <div className="border border-base-300 rounded-lg p-4">
            <ul className="space-y-1">
              {appointments.map(({ date, task }) => (
                <li
                  key={`${date}-${task.id}`}
                  className="text-sm flex items-baseline gap-1.5"
                >
                  <span className="text-base-content/25 shrink-0">·</span>
                  {task.text}
                </li>
              ))}
            </ul>
          </div>
        </div>
      )}

      {/* Important slots */}
      {importantSlots.length > 0 && (
        <div>
          <SectionHeader title="Important" />
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
            {importantSlots.map(({ slot }) => (
              <SlotCard
                key={slot.slot_type}
                slot={slot}
                slotTypes={slotTypes}
                scheduledCounts={week.scheduled_counts}
                scheduledItems={week.scheduled_items}
              />
            ))}
          </div>
        </div>
      )}

      {/* Regular week slots */}
      {regularSlots.length > 0 && (
        <div>
          <SectionHeader title="Week Slots" />
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
            {regularSlots.map(({ slot }) => (
              <SlotCard
                key={slot.slot_type}
                slot={slot}
                slotTypes={slotTypes}
                scheduledCounts={week.scheduled_counts}
                scheduledItems={week.scheduled_items}
              />
            ))}
          </div>
        </div>
      )}
    </div>
  );
}

// ── Daily schedule ────────────────────────────────────────────────────────────

function DayCard({
  day,
  slotTypes,
}: {
  day: Day;
  slotTypes: Record<string, SlotTypeCfg>;
}) {
  const appointments = day.resolved_routines
    .flatMap((r) => r.tasks)
    .filter((t) => t.appointment);
  const insertions = day.insertions
    .map((ins) => ({ ...ins, tasks: ins.tasks.filter((t) => !t.appointment) }))
    .filter((ins) => ins.tasks.length > 0);
  const empty = appointments.length === 0 && insertions.length === 0;

  return (
    <div className="border border-base-300 rounded-lg p-2.5 min-w-[120px] flex flex-col gap-2">
      <div className="text-xs font-semibold text-center pb-1.5 border-b border-base-300">
        {DAY_ABBREVS[day.day_of_week - 1]}
      </div>

      {empty && (
        <div className="text-xs text-base-content/25 italic text-center py-1">
          —
        </div>
      )}

      {appointments.length > 0 && (
        <ul className="space-y-0.5">
          {appointments.map((appt) => (
            <li
              key={appt.id}
              className="text-xs font-semibold leading-tight flex gap-1"
            >
              <span className="text-base-content/25 shrink-0">·</span>
              {appt.text}
            </li>
          ))}
        </ul>
      )}

      {insertions.map((ins) => (
        <div key={ins.id} className="space-y-0.5">
          <div className="text-xs text-base-content/40 font-medium leading-none">
            {slotTypes[ins.name]?.label ?? ins.name}
          </div>
          <ul className="space-y-0.5">
            {sorted(ins.tasks).map((task) => (
              <li
                key={task.id}
                className={`text-xs leading-tight${task.important ? " font-semibold" : ""}`}
              >
                <div className="flex gap-1">
                  <span className="text-base-content/25 shrink-0">·</span>
                  {task.text}
                </div>
                {task.children?.length > 0 && (
                  <ul className="ml-2.5 space-y-0.5">
                    {sorted(task.children).map((child) => (
                      <li
                        key={child.id}
                        className={`flex gap-1${child.important ? " font-semibold" : ""}`}
                      >
                        <span className="text-base-content/25 shrink-0">·</span>
                        {child.text}
                      </li>
                    ))}
                  </ul>
                )}
              </li>
            ))}
          </ul>
        </div>
      ))}
    </div>
  );
}

function DailySchedulePanel({ week }: { week: Week }) {
  return (
    <div>
      <SectionHeader title="Daily Schedule" />
      <div className="overflow-x-auto pb-2">
        <div className="grid grid-cols-7 gap-2" style={{ minWidth: "56rem" }}>
          {week.days.map((day) => (
            <DayCard key={day.id} day={day} slotTypes={week.slot_targets} />
          ))}
        </div>
      </div>
    </div>
  );
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function WeekOverviewPage() {
  const { startDate } = useParams<{ startDate: string }>();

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
  });

  return (
    <WeekLayout>
      {isLoading && (
        <div className="flex items-center justify-center h-full text-base-content/40 text-sm">
          Loading…
        </div>
      )}
      {isError && (
        <div className="flex items-center justify-center h-full text-error text-sm">
          Failed to load week.
        </div>
      )}
      {week && (
        <div className="h-full overflow-y-auto">
          <div className="max-w-6xl mx-auto px-6 py-5">
            <WeekSlotsPanel week={week} />
            <DailySchedulePanel week={week} />
          </div>
        </div>
      )}
    </WeekLayout>
  );
}
