import { describe, expect, it } from "vitest";
import { buildCols } from "./buildCols";
import type { Day, Week, SlotTrackCfg } from "../types";

// ── Helpers ───────────────────────────────────────────────────────────────────

function makeTask(id: number, text: string, containerId = 0) {
  return {
    id,
    kind: "item" as const,
    text,
    order_key: String(id).padStart(6, "0"),
    important: false,
    appointment: false,
    core_task: false,
    highlight: false,
    satisfies: [],
    applies: [],
    requires: null,
    short_name: null,
    slot_name: null,
    only_tags: [],
    except_tags: [],
    container_id: containerId,
    children: [],
  };
}

function makeDay(overrides: Partial<Day>): Day {
  return {
    id: 1,
    date: "2026-05-11",
    day_of_week: 1,
    tags: ["mon", "weekday"],
    layout: null,
    exclude_agenda: false,
    tags_customized: false,
    insertions: [],
    resolved_routines: [],
    slot_order: [],
    full_slot_order: [],
    agenda_items: [],
    day_tags_container_id: 1,
    day_tasks: [],
    day_inbox_container_id: 2,
    day_inbox_tasks: [],
    hidden_gating_tags: [],
    ...overrides,
  };
}

function makeWeek(days: Day[]): Week {
  return {
    id: 1,
    start_date: "2026-05-11",
    end_date: "2026-05-17",
    quote: null,
    config: {},
    slot_registry: {},
    slot_targets: {},
    days,
    week_slots: [],
    scheduled_counts: {},
    scheduled_items: {},
    appointment_items: [],
    untagged_items: [],
  };
}

// ── Orphan slot tests ─────────────────────────────────────────────────────────

describe("buildCols orphan slots", () => {
  const slotRegistry: Record<string, SlotTrackCfg> = {
    afternoon_tasks: { label: "Afternoon Tasks", scope: "day", tags: [], offers: [] },
    main_tasks: { label: "Main Tasks", scope: "day", tags: [], offers: ["*"] },
  };

  it("shows a slot with tasks that was removed from the template (hidden: true)", () => {
    const day = makeDay({
      // afternoon_tasks not in full_slot_order — removed from template
      full_slot_order: ["main_tasks"],
      slot_order: ["main_tasks"],
      insertions: [
        { id: 10, name: "main_tasks", display_name: null, container_id: 10, tasks: [] },
        {
          id: 11,
          name: "afternoon_tasks",
          display_name: null,
          container_id: 11,
          tasks: [makeTask(101, "Dermaroller", 11), makeTask(102, "Haircut", 11)],
        },
      ],
    });

    const cols = buildCols(makeWeek([day]), undefined, slotRegistry);
    const dayCol = cols.find((c) => c.date === "2026-05-11")!;
    const orphan = dayCol.slots.find((s) => s.label === "Afternoon Tasks");

    expect(orphan).toBeDefined();
    expect(orphan!.hidden).toBe(true);
    expect(orphan!.items).toHaveLength(2);
    expect(orphan!.items.map((i) => i.text)).toEqual(["Dermaroller", "Haircut"]);
  });

  it("does not show a slot removed from the template when it has no tasks", () => {
    const day = makeDay({
      full_slot_order: ["main_tasks"],
      slot_order: ["main_tasks"],
      insertions: [
        { id: 10, name: "main_tasks", display_name: null, container_id: 10, tasks: [] },
        { id: 11, name: "afternoon_tasks", display_name: null, container_id: 11, tasks: [] },
      ],
    });

    const cols = buildCols(makeWeek([day]), undefined, slotRegistry);
    const dayCol = cols.find((c) => c.date === "2026-05-11")!;
    const orphan = dayCol.slots.find((s) => s.label === "Afternoon Tasks");

    expect(orphan).toBeUndefined();
  });

  it("does not duplicate a slot that is already in full_slot_order and has tasks", () => {
    const day = makeDay({
      full_slot_order: ["afternoon_tasks"],
      slot_order: [],
      insertions: [
        {
          id: 11,
          name: "afternoon_tasks",
          display_name: null,
          container_id: 11,
          tasks: [makeTask(101, "Dermaroller", 11)],
        },
      ],
    });

    const cols = buildCols(makeWeek([day]), undefined, slotRegistry);
    const dayCol = cols.find((c) => c.date === "2026-05-11")!;
    const matches = dayCol.slots.filter((s) => s.label === "Afternoon Tasks");

    expect(matches).toHaveLength(1);
  });
});
