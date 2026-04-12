import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { addDays, isoFromYMD, logicalTodayIso, mondayOfIso, sundayOfIso, ymdFromIso } from "./dateNav";

// Week of 2026-04-06 (Mon) – 2026-04-12 (Sun)

describe("mondayOfIso", () => {
  it("Monday → same day", () => expect(mondayOfIso("2026-04-06")).toBe("2026-04-06"));
  it("Tuesday → previous Monday", () => expect(mondayOfIso("2026-04-07")).toBe("2026-04-06"));
  it("Wednesday → previous Monday", () => expect(mondayOfIso("2026-04-08")).toBe("2026-04-06"));
  it("Saturday → previous Monday", () => expect(mondayOfIso("2026-04-11")).toBe("2026-04-06"));
  it("Sunday → Monday 6 days prior (not next Monday)", () =>
    expect(mondayOfIso("2026-04-12")).toBe("2026-04-06"));
  it("crosses month boundary", () => expect(mondayOfIso("2026-05-01")).toBe("2026-04-27"));
  it("crosses year boundary (Jan 1 2026 = Thursday)", () =>
    expect(mondayOfIso("2026-01-01")).toBe("2025-12-29"));
});

describe("sundayOfIso", () => {
  it("Sunday → same day", () => expect(sundayOfIso("2026-04-12")).toBe("2026-04-12"));
  it("Monday → previous Sunday", () => expect(sundayOfIso("2026-04-06")).toBe("2026-04-05"));
  it("Saturday → previous Sunday", () => expect(sundayOfIso("2026-04-11")).toBe("2026-04-05"));
  it("Wednesday → previous Sunday", () => expect(sundayOfIso("2026-04-08")).toBe("2026-04-05"));
  it("crosses month boundary", () => expect(sundayOfIso("2026-05-01")).toBe("2026-04-26"));
  it("crosses year boundary (Jan 1 2026 = Thursday)", () =>
    expect(sundayOfIso("2026-01-01")).toBe("2025-12-28"));
});

describe("isoFromYMD / ymdFromIso round-trip", () => {
  it("formats and parses without zero-padding months/days", () => {
    expect(isoFromYMD("2026", "4", "6")).toBe("2026-04-06");
    expect(ymdFromIso("2026-04-06")).toBe("2026/4/6");
  });
  it("preserves double-digit month/day", () => {
    expect(isoFromYMD("2026", "12", "31")).toBe("2026-12-31");
    expect(ymdFromIso("2026-12-31")).toBe("2026/12/31");
  });
});

describe("logicalTodayIso", () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it("returns the calendar date when at or after the cutoff hour", () => {
    vi.setSystemTime(new Date("2026-04-14T03:00:00")); // exactly 3 AM Monday
    expect(logicalTodayIso(3)).toBe("2026-04-14");
  });

  it("returns the previous calendar date when before the cutoff hour", () => {
    vi.setSystemTime(new Date("2026-04-14T02:59:00")); // 2:59 AM Monday
    expect(logicalTodayIso(3)).toBe("2026-04-13"); // still Sunday
  });

  it("rolls back across a month boundary", () => {
    vi.setSystemTime(new Date("2026-05-01T01:00:00")); // 1 AM May 1
    expect(logicalTodayIso(3)).toBe("2026-04-30");
  });

  it("cutoffHour=0 disables the rollback (always returns calendar date)", () => {
    vi.setSystemTime(new Date("2026-04-14T00:30:00")); // 12:30 AM Monday
    expect(logicalTodayIso(0)).toBe("2026-04-14");
  });

  it("respects a custom cutoff hour", () => {
    vi.setSystemTime(new Date("2026-04-14T05:00:00")); // 5 AM Monday, cutoff=6
    expect(logicalTodayIso(6)).toBe("2026-04-13");
    vi.setSystemTime(new Date("2026-04-14T06:00:00")); // exactly 6 AM
    expect(logicalTodayIso(6)).toBe("2026-04-14");
  });
});

describe("addDays", () => {
  it("adds positive days", () => expect(addDays("2026-04-06", 7)).toBe("2026-04-13"));
  it("adds negative days", () => expect(addDays("2026-04-06", -1)).toBe("2026-04-05"));
  it("crosses month boundary", () => expect(addDays("2026-04-30", 2)).toBe("2026-05-02"));
  it("crosses year boundary", () => expect(addDays("2025-12-30", 3)).toBe("2026-01-02"));
});
