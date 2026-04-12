/**
 * URL and date navigation utilities for the /planner/:view/:year/:month/:day
 * URL scheme.
 */

/** Parse React Router year/month/day params into a YYYY-MM-DD ISO date. */
export function isoFromYMD(year: string, month: string, day: string): string {
  return `${year}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
}

/** Format a YYYY-MM-DD ISO date as "Y/M/D" URL path segments (no zero-padding). */
export function ymdFromIso(iso: string): string {
  const [y, m, d] = iso.split("-");
  return `${Number(y)}/${Number(m)}/${Number(d)}`;
}

/** Add N days to a YYYY-MM-DD ISO date, returning a new ISO date. */
export function addDays(iso: string, n: number): string {
  const d = new Date(iso + "T00:00:00");
  d.setDate(d.getDate() + n);
  return d.toLocaleDateString("en-CA");
}

/** Today's date as YYYY-MM-DD. */
export function todayIso(): string {
  return new Date().toLocaleDateString("en-CA");
}

/** Return the Monday of the week containing the given ISO date (YYYY-MM-DD). */
export function mondayOfIso(iso: string): string {
  const d = new Date(iso + "T00:00:00");
  const dow = d.getDay();
  const offset = dow === 0 ? -6 : 1 - dow;
  d.setDate(d.getDate() + offset);
  return d.toLocaleDateString("en-CA");
}

/** Return the Sunday of the week containing the given ISO date (YYYY-MM-DD). */
export function sundayOfIso(iso: string): string {
  const d = new Date(iso + "T00:00:00");
  d.setDate(d.getDate() - d.getDay());
  return d.toLocaleDateString("en-CA");
}

/** Map URL path segment → PLANNER_VIEWS id. */
export const VIEW_SEGMENT_TO_ID: Record<string, string> = {
  week: "classic",
  dense: "dense",
  "7days": "seven-days",
  "5days": "five-days",
};

/** Map PLANNER_VIEWS id → URL path segment. */
export const VIEW_ID_TO_SEGMENT: Record<string, string> = {
  classic: "week",
  dense: "dense",
  "seven-days": "7days",
  "five-days": "5days",
};
