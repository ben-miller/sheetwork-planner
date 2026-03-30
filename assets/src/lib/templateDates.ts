/**
 * Compute which day dates count as "past" for the template view snapshot query.
 * When freezeToday is true, today is included (frozen, non-draggable).
 * When freezeToday is false, today behaves like a future day (live template, draggable).
 */
export function computePastDates(
  days: { date: string }[],
  today: string,
  freezeToday: boolean,
): string[] {
  return days
    .filter((d) => d.date < today || (freezeToday && d.date === today))
    .map((d) => d.date);
}
