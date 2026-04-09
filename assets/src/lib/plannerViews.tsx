import type { ReactNode } from "react";
import type { DayCol } from "./buildCols";

export type PlannerViewLayoutProps = {
  overrideTitle?: string;
  overrideTitleTarget?: string; // week start date to navigate to when clicking the title
  disableNav?: boolean;
};

export type PlannerView = {
  id: string;
  label: string;
  getLayoutProps?: (weekStartDate: string) => PlannerViewLayoutProps;
  render: (args: {
    cols: DayCol[];
    nextCols: DayCol[];
    pdfSrc: string;
    weekStartDate: string;
    renderCol: (col: DayCol) => ReactNode;
  }) => ReactNode;
};

// Exported for testing
export function nextMondayWithinDays(todayStr: string, n: number): boolean {
  const todayDate = new Date(todayStr + "T00:00:00");
  const dow = todayDate.getDay(); // 0=Sun, 1=Mon, …, 6=Sat
  const daysUntilNextMon = dow === 0 ? 1 : 8 - dow;
  const endStr = new Date(todayDate.getTime() + (n - 1) * 86400000).toLocaleDateString("en-CA");
  const nextMonStr = new Date(todayDate.getTime() + daysUntilNextMon * 86400000).toLocaleDateString("en-CA");
  return nextMonStr <= endStr;
}

function mondayOf(d: Date): string {
  const dow = d.getDay();
  const offset = dow === 0 ? -6 : 1 - dow;
  const mon = new Date(d);
  mon.setDate(mon.getDate() + offset);
  return mon.toLocaleDateString("en-CA");
}

function formatRange(startStr: string, endStr: string): string {
  const s = new Date(startStr + "T00:00:00");
  const e = new Date(endStr + "T00:00:00");
  const months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
  if (s.getMonth() === e.getMonth()) {
    return `${months[s.getMonth()]} ${s.getDate()}–${e.getDate()}`;
  }
  return `${months[s.getMonth()]} ${s.getDate()} – ${months[e.getMonth()]} ${e.getDate()}`;
}

function windowStart(weekStartDate: string, n: number): string {
  const today = new Date().toLocaleDateString("en-CA");
  // On future weeks, start from the week's Monday rather than today
  return today >= weekStartDate ? today : weekStartDate;
}

export const PLANNER_VIEWS: PlannerView[] = [
  {
    id: "classic",
    label: "Classic",
    render: ({ cols, renderCol }) => <>{cols.map((col) => renderCol(col))}</>,
  },
  {
    id: "seven-days",
    label: "7 Days",
    getLayoutProps: (weekStartDate) => {
      const start = windowStart(weekStartDate, 7);
      const end = new Date(start + "T00:00:00");
      end.setDate(end.getDate() + 6);
      return {
        overrideTitle: formatRange(start, end.toLocaleDateString("en-CA")),
        overrideTitleTarget: mondayOf(new Date()),
      };
    },
    render: ({ cols, nextCols, weekStartDate, renderCol }) => {
      const start = windowStart(weekStartDate, 7);
      const end = new Date(start + "T00:00:00");
      end.setDate(end.getDate() + 6);
      const endStr = end.toLocaleDateString("en-CA");

      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const currentDays = cols.filter((c) => c.date != null && c.date >= start && c.date <= endStr);
      const nextWeekInbox = cols.find((c) => c.id === "next-week") ?? null;
      const nextDays = nextCols.filter((c) => c.date != null && c.date >= start && c.date <= endStr);
      const needsSeparator = currentDays.length > 0 && nextDays.length > 0;

      return (
        <>
          {inboxCol && renderCol(inboxCol)}
          {currentDays.map((col) => renderCol(col))}
          {needsSeparator && nextWeekInbox && renderCol(nextWeekInbox)}
          {nextDays.map((col) => renderCol(col))}
        </>
      );
    },
  },
  {
    id: "five-days",
    label: "5 Days",
    getLayoutProps: (weekStartDate) => {
      const start = windowStart(weekStartDate, 5);
      const end = new Date(start + "T00:00:00");
      end.setDate(end.getDate() + 4);
      return {
        overrideTitle: formatRange(start, end.toLocaleDateString("en-CA")),
        overrideTitleTarget: mondayOf(new Date()),
      };
    },
    render: ({ cols, nextCols, weekStartDate, renderCol }) => {
      const start = windowStart(weekStartDate, 5);
      const end = new Date(start + "T00:00:00");
      end.setDate(end.getDate() + 4);
      const endStr = end.toLocaleDateString("en-CA");

      const nextMonWithin5 = nextMondayWithinDays(start, 5);

      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const nextWeekInbox = cols.find((c) => c.id === "next-week") ?? null;
      const currentDays = cols.filter((c) => c.date != null && c.date >= start && c.date <= endStr);
      const nextDays = nextCols.filter((c) => c.date != null && c.date >= start && c.date <= endStr);

      return (
        <>
          {inboxCol && renderCol(inboxCol)}
          {!nextMonWithin5 && nextWeekInbox && renderCol(nextWeekInbox)}
          {currentDays.map((col) => renderCol(col))}
          {nextMonWithin5 && nextWeekInbox && renderCol(nextWeekInbox)}
          {nextDays.map((col) => renderCol(col))}
        </>
      );
    },
  },
  {
    id: "dense",
    label: "Dense",
    render: ({ cols, pdfSrc, renderCol }) => {
      const byDow = (dow: number) => cols.find((c) => c.dayOfWeek === dow) ?? null;
      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const nextCol = cols.find((c) => c.id === "next-week") ?? null;
      const pairs: [DayCol | null, DayCol | null][] = [
        [byDow(1), byDow(5)],
        [byDow(2), byDow(6)],
        [byDow(3), byDow(7)],
        [byDow(4), nextCol],
      ];
      return (
        <>
          {inboxCol && (
            <div className="flex-1 min-w-0 h-full flex flex-col min-h-0">
              {renderCol(inboxCol)}
            </div>
          )}
          {pairs.map(([top, bottom], i) => (
            // biome-ignore lint/suspicious/noArrayIndexKey: stable pairing order
            <div key={i} className="flex-1 min-w-0 h-full flex flex-col gap-2 min-h-0">
              <div className={`flex flex-col min-h-0 ${bottom ? "flex-1" : "h-full"}`}>
                {top && renderCol(top)}
              </div>
              {bottom && (
                <div className="flex-1 flex flex-col min-h-0">
                  {renderCol(bottom)}
                </div>
              )}
            </div>
          ))}
          <div className="[flex:2] min-w-0 h-full min-h-0 border border-base-300 rounded-lg overflow-hidden">
            {pdfSrc && (
              <iframe
                src={pdfSrc}
                className="w-full h-full border-none"
                title="Weekly worksheet PDF"
              />
            )}
          </div>
        </>
      );
    },
  },
];
