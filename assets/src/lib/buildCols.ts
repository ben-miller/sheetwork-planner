import { asItemId, asSlotId, type ItemId, type SlotId } from "./dndProjection";
import type { SlotTrackCfg, Week } from "../types";

// ── Implicit day tags (by day-of-week) ────────────────────────────────────────

export const IMPLICIT_DAY_TAGS: Record<number, string[]> = {
  1: ["mon", "weekday"],
  2: ["tue", "weekday"],
  3: ["wed", "weekday"],
  4: ["thu", "weekday"],
  5: ["fri", "weekday"],
  6: ["sat", "weekend"],
  7: ["sun", "weekend"],
};

// ── Types ─────────────────────────────────────────────────────────────────────

export type SlotItem = {
  id: ItemId;
  taskId: number;
  containerId: number;
  text: string;
  important?: boolean;
  appointment?: boolean;
  satisfies: string[];
  applies: string[];
  requires: string | null;
  onlyTags: string[];
};

export type Slot = {
  id: SlotId;
  containerId: number | null;
  // Set when containerId is null (virtual day) so the drop handler can request materialization.
  virtualDate?: string;
  virtualSlotName?: string;
  label: string;
  items: SlotItem[];
  offers: string[];
  hidden?: boolean;
};

export type AgendaItem = { text: string; bold: boolean };

export type DayCol = {
  id: string;
  dayId: number | null;
  dayOfWeek?: number;
  header: string;
  subHeader?: string;
  date?: string;
  slots: Slot[];
  tags: string[];
  customTags: string[];
  appliedTags: string[];
  agendaItems: AgendaItem[];
  layout: "pinned" | "crammed" | null;
  tagsCustomized: boolean;
  layoutPinnedMismatch: boolean;
  hiddenGatingTags: string[];
};

// ── Helpers ───────────────────────────────────────────────────────────────────

const DAY_NAMES = [
  "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday",
];

export function sortedItems(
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
    only_tags?: string[];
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
      onlyTags: t.only_tags ?? [],
    }));
}

// ── buildCols ─────────────────────────────────────────────────────────────────

export function buildCols(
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
    header: "This Week",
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
    agendaItems: [],
    layout: null,
    tagsCustomized: false,
    layoutPinnedMismatch: false,
    hiddenGatingTags: [],
  };

  const dayCols: DayCol[] = week.days.map((day) => {
    // Virtual days have id: null — use date as the unique key for slots/cols.
    const dayKey = day.id ?? day.date;
    const insertionsByName = Object.fromEntries(
      day.insertions.map((ins) => [ins.name, ins]),
    );
    const visibleNames = new Set(day.slot_order);
    const dayInboxSlotId = asSlotId(`day_inbox:${dayKey}`);
    const isVirtual = day.id === null;
    const dayInboxSlot: Slot = {
      id: dayInboxSlotId,
      containerId: day.day_inbox_container_id,
      ...(isVirtual && { virtualDate: day.date, virtualSlotName: "day_inbox" }),
      label: "Inbox",
      items: sortedItems(day.day_inbox_tasks ?? [], dayInboxSlotId),
      offers: ["*"],
    };
    const allDaySlotId = asSlotId(`day_tags:${dayKey}`);
    const allDaySlot: Slot = {
      id: allDaySlotId,
      containerId: day.day_tags_container_id,
      ...(isVirtual && { virtualDate: day.date, virtualSlotName: "day_tags" }),
      label: "Day Tags",
      items: sortedItems(day.day_tasks ?? [], allDaySlotId),
      offers: slotRegistry["day_tags"]?.offers ?? ["day-tag"],
    };
    const orderedSlots: Slot[] = (day.full_slot_order ?? day.slot_order)
      .filter((name) => {
        // Require slot registry entry and an insertion container (may be virtual with null container_id).
        if (!slotRegistry[name] || !insertionsByName[name])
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
        ];
        const slotId = asSlotId(`${name}:${dayKey}`);
        const items = sortedItems(ins?.tasks ?? [], slotId);
        return {
          id: slotId,
          containerId: ins.container_id,
          ...(isVirtual && { virtualDate: day.date, virtualSlotName: name }),
          label: slotRegistry[name].label ?? name,
          items,
          offers,
          hidden,
        };
      });
    const coveredNames = new Set((day.full_slot_order ?? day.slot_order));
    const orphanSlots: Slot[] = Object.entries(insertionsByName)
      .filter(([name, ins]) => !coveredNames.has(name) && (ins?.tasks?.length ?? 0) > 0)
      .map(([name, ins]) => {
        const slotId = asSlotId(`${name}:${dayKey}`);
        return {
          id: slotId,
          containerId: ins.container_id,
          ...(isVirtual && { virtualDate: day.date, virtualSlotName: name }),
          label: slotRegistry[name]?.label ?? name,
          items: sortedItems(ins?.tasks ?? [], slotId),
          offers: [],
          hidden: true,
        };
      });
    const slots: Slot[] = [dayInboxSlot, allDaySlot, ...orderedSlots, ...orphanSlots];
    const d = new Date(day.date + "T00:00:00");
    const subHeader = `${d.getMonth() + 1}/${d.getDate()}`;
    const implicit = IMPLICIT_DAY_TAGS[day.day_of_week] ?? [];
    const customTags = [
      ...(day.tags ?? []).filter((t) => !implicit.includes(t)),
      ...(day.exclude_agenda ? ["exclude-agenda"] : []),
    ];
    const customTagSet = new Set(customTags);
    const appliedTags = [
      ...new Set(slots.flatMap((s) => s.items.flatMap((i) => i.applies))),
    ].filter((t) => !customTagSet.has(t));
    const hasLayoutPinned = day.layout === "pinned";
    const layoutPinnedMismatch =
      hasLayoutPinned &&
      (day.resolved_routines ?? []).some((r) => r.tasks.length > 0 && r.column == null);
    const hiddenGatingTags = day.hidden_gating_tags ?? [];
    return {
      id: `day-${dayKey}`,
      dayId: day.id,
      dayOfWeek: day.day_of_week,
      header: DAY_NAMES[day.day_of_week - 1],
      subHeader,
      date: day.date,
      slots,
      tags: day.tags,
      customTags,
      appliedTags,
      agendaItems: day.agenda_items,
      layout: day.layout,
      tagsCustomized: day.tags_customized,
      layoutPinnedMismatch,
      hiddenGatingTags,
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
            label: "Inbox",
            items: sortedItems(nextInbox?.tasks ?? [], asSlotId("next-slot")),
            offers: ["*"],
          },
        ]
      : [],
    tags: [],
    customTags: [],
    appliedTags: [],
    agendaItems: [],
    layout: null,
    tagsCustomized: false,
    layoutPinnedMismatch: false,
    hiddenGatingTags: [],
  };

  return [inboxCol, ...dayCols, nextCol];
}
