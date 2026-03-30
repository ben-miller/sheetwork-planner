import { describe, expect, it } from "vitest";
import { computePastDates } from "./templateDates";

const DAYS = [
  { date: "2026-03-20" }, // Friday (past)
  { date: "2026-03-21" }, // Saturday (past)
  { date: "2026-03-22" }, // Sunday (today)
  { date: "2026-03-23" }, // Monday (future)
  { date: "2026-03-24" }, // Tuesday (future)
];
const TODAY = "2026-03-22";

describe("computePastDates", () => {
  it("excludes today and future when freezeToday is false", () => {
    const result = computePastDates(DAYS, TODAY, false);
    expect(result).toEqual(["2026-03-20", "2026-03-21"]);
  });

  it("includes today when freezeToday is true", () => {
    const result = computePastDates(DAYS, TODAY, true);
    expect(result).toEqual(["2026-03-20", "2026-03-21", "2026-03-22"]);
  });

  it("never includes future dates regardless of freezeToday", () => {
    const result = computePastDates(DAYS, TODAY, true);
    expect(result).not.toContain("2026-03-23");
    expect(result).not.toContain("2026-03-24");
  });

  it("returns empty when all days are future", () => {
    const futureDays = [{ date: "2026-03-23" }, { date: "2026-03-24" }];
    expect(computePastDates(futureDays, TODAY, true)).toEqual([]);
    expect(computePastDates(futureDays, TODAY, false)).toEqual([]);
  });
});
