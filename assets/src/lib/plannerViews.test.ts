import { describe, expect, it } from "vitest";
import { nextMondayWithinDays } from "./plannerViews";

// Week of 2026-04-06 (Mon) through 2026-04-12 (Sun)
describe("nextMondayWithinDays(today, 5)", () => {
  it("Mon: next Mon is +7 days — not within 5", () =>
    expect(nextMondayWithinDays("2026-04-06", 5)).toBe(false));

  it("Tue: next Mon is +6 days — not within 5", () =>
    expect(nextMondayWithinDays("2026-04-07", 5)).toBe(false));

  it("Wed: next Mon is +5 days — not within 5 (boundary)", () =>
    expect(nextMondayWithinDays("2026-04-08", 5)).toBe(false));

  it("Thu: next Mon is +4 days — within 5 (boundary)", () =>
    expect(nextMondayWithinDays("2026-04-09", 5)).toBe(true));

  it("Fri: next Mon is +3 days — within 5", () =>
    expect(nextMondayWithinDays("2026-04-10", 5)).toBe(true));

  it("Sat: next Mon is +2 days — within 5", () =>
    expect(nextMondayWithinDays("2026-04-11", 5)).toBe(true));

  it("Sun: next Mon is +1 day — within 5", () =>
    expect(nextMondayWithinDays("2026-04-12", 5)).toBe(true));
});
