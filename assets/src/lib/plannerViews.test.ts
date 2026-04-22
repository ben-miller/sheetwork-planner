import { describe, expect, it } from "vitest";
import { PLANNER_VIEWS } from "./plannerViews";
import type { DayCol } from "./buildCols";

// ── Helpers ───────────────────────────────────────────────────────────────────

function makeCol(overrides: Partial<DayCol> & { id: string }): DayCol {
  return {
    dayId: null,
    header: overrides.id,
    slots: [],
    tags: [],
    customTags: [],
    appliedTags: [],
    agendaItems: [],
    layout: null,
    tagsCustomized: false,
    layoutPinnedMismatch: false,
    hiddenGatingTags: [],
    ...overrides,
  };
}

function dayCol(date: string): DayCol {
  return makeCol({ id: `day-${date}`, date });
}

// Calls render() and returns the ids of cols passed to renderCol, in order.
function renderOrder(
  viewId: string,
  cols: DayCol[],
  nextCols: DayCol[],
  windowStart: string,
): string[] {
  const view = PLANNER_VIEWS.find((v) => v.id === viewId)!;
  const order: string[] = [];
  view.render({
    cols,
    nextCols,
    pdfSrc: "",
    weekStartDate: windowStart,
    renderCol: (col) => { order.push(col.id); return col.id; },
  });
  return order;
}

// ── Column ordering tests ─────────────────────────────────────────────────────

describe("seven-days view column ordering", () => {
  // Scenario: today is Sunday Apr 12. The 7-day window is Apr 12–18.
  // cols  = current DB week (Mon Apr 6 – Sun Apr 12)
  // nextCols = next DB week (Mon Apr 13 – Sun Apr 19)
  // Expected: inbox → Sun Apr 12 → next-week → Mon–Sat Apr 13–18

  const windowStart = "2026-04-12"; // Sunday
  const inboxCol = makeCol({ id: "inbox" });
  const nextWeekCol = makeCol({ id: "next-week" });
  const sundayCol = dayCol("2026-04-12");
  // Days from current DB week outside the window (Mon–Sat Apr 6–11) — should not appear.
  const currentWeekEarlier = [
    dayCol("2026-04-06"), dayCol("2026-04-07"), dayCol("2026-04-08"),
    dayCol("2026-04-09"), dayCol("2026-04-10"), dayCol("2026-04-11"),
  ];
  const cols = [...currentWeekEarlier, sundayCol, inboxCol, nextWeekCol];

  const nextDayCols = [
    dayCol("2026-04-13"), dayCol("2026-04-14"), dayCol("2026-04-15"),
    dayCol("2026-04-16"), dayCol("2026-04-17"), dayCol("2026-04-18"),
    dayCol("2026-04-19"), // Sunday Apr 19 is outside the 7-day window
  ];

  it("renders next-week column after current-week days, before next-week days", () => {
    const order = renderOrder("seven-days", cols, nextDayCols, windowStart);
    const nextWeekIdx = order.indexOf("next-week");
    const sundayIdx = order.indexOf("day-2026-04-12");
    const mondayIdx = order.indexOf("day-2026-04-13");

    expect(nextWeekIdx).toBeGreaterThan(sundayIdx);
    expect(nextWeekIdx).toBeLessThan(mondayIdx);
  });

  it("does not include days outside the 7-day window", () => {
    const order = renderOrder("seven-days", cols, nextDayCols, windowStart);
    expect(order).not.toContain("day-2026-04-06");
    expect(order).not.toContain("day-2026-04-11");
    expect(order).not.toContain("day-2026-04-19");
  });

  it("full order: inbox → Sun → next-week → Mon–Sat", () => {
    const order = renderOrder("seven-days", cols, nextDayCols, windowStart);
    expect(order).toEqual([
      "inbox",
      "day-2026-04-12",
      "next-week",
      "day-2026-04-13", "day-2026-04-14", "day-2026-04-15",
      "day-2026-04-16", "day-2026-04-17", "day-2026-04-18",
    ]);
  });

  it("when window starts on Monday, next-week renders at the end", () => {
    // Normal week: Mon–Sun entirely in current week, no overlap with nextCols.
    const monStart = "2026-04-13";
    const monCols = [
      inboxCol,
      nextWeekCol,
      dayCol("2026-04-13"), dayCol("2026-04-14"), dayCol("2026-04-15"),
      dayCol("2026-04-16"), dayCol("2026-04-17"), dayCol("2026-04-18"),
      dayCol("2026-04-19"),
    ];
    const order = renderOrder("seven-days", monCols, [], monStart);
    expect(order.at(-1)).toBe("next-week");
    expect(order[0]).toBe("inbox");
  });
});

// ── fullHeight flag ───────────────────────────────────────────────────────────

describe("PlannerView fullHeight flag", () => {
  it("dense view has fullHeight: true", () => {
    const dense = PLANNER_VIEWS.find((v) => v.id === "dense")!;
    expect(dense.fullHeight).toBe(true);
  });

  it("dense-legacy view has fullHeight: true", () => {
    const legacy = PLANNER_VIEWS.find((v) => v.id === "dense-legacy")!;
    expect(legacy.fullHeight).toBe(true);
  });

  it("classic, seven-days, and five-days views do not have fullHeight set", () => {
    for (const id of ["classic", "seven-days", "five-days"]) {
      const view = PLANNER_VIEWS.find((v) => v.id === id)!;
      expect(view.fullHeight).toBeFalsy();
    }
  });
});

describe("five-days view column ordering", () => {
  const windowStart = "2026-04-12"; // Sunday
  const inboxCol = makeCol({ id: "inbox" });
  const nextWeekCol = makeCol({ id: "next-week" });
  const cols = [inboxCol, nextWeekCol, dayCol("2026-04-12")];
  const nextDayCols = [
    dayCol("2026-04-13"), dayCol("2026-04-14"), dayCol("2026-04-15"),
    dayCol("2026-04-16"), dayCol("2026-04-17"),
  ];

  it("renders next-week after current-week days, before next-week days", () => {
    const order = renderOrder("five-days", cols, nextDayCols, windowStart);
    const nextWeekIdx = order.indexOf("next-week");
    const sundayIdx = order.indexOf("day-2026-04-12");
    const mondayIdx = order.indexOf("day-2026-04-13");

    expect(nextWeekIdx).toBeGreaterThan(sundayIdx);
    expect(nextWeekIdx).toBeLessThan(mondayIdx);
  });
});
