import type { ReactNode } from "react";
import { todayIso, ymdFromIso } from "./dateNav";
import type { DayCol } from "./buildCols";

export type PlannerViewLayoutProps = {
  overrideTitle?: string;
  overrideTitleTarget?: string; // full URL path to navigate to when clicking the title
  disableNav?: boolean;
};

export type PlannerView = {
  id: string;
  label: string;
  getLayoutProps?: (windowStart: string) => PlannerViewLayoutProps;
  /** Returns the visible date range for PDF rendering, or null to use the full-week PDF. */
  getDateRange?: (windowStart: string) => { from: string; to: string } | null;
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

function formatRange(startStr: string, endStr: string): string {
  const s = new Date(startStr + "T00:00:00");
  const e = new Date(endStr + "T00:00:00");
  const months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
  if (s.getMonth() === e.getMonth()) {
    return `${months[s.getMonth()]} ${s.getDate()}–${e.getDate()}`;
  }
  return `${months[s.getMonth()]} ${s.getDate()} – ${months[e.getMonth()]} ${e.getDate()}`;
}

function windowEnd(windowStart: string, n: number): string {
  const d = new Date(windowStart + "T00:00:00");
  d.setDate(d.getDate() + n - 1);
  return d.toLocaleDateString("en-CA");
}

function todayDenseUrl(): string {
  return `/planner/dense/${ymdFromIso(todayIso())}`;
}

// ── CondensedCol ─────────────────────────────────────────────────────────────
// Renders a day column in compact form (inbox slot only).

function CondensedCol({
  col,
  renderCol,
}: {
  col: DayCol;
  renderCol: (col: DayCol) => ReactNode;
}) {
  const displayCol = { ...col, slots: col.slots.slice(0, 1), customTags: [], appliedTags: [], layoutPinnedMismatch: false, hiddenGatingTags: [] };
  return (
    <div className="shrink-0">
      {renderCol(displayCol)}
    </div>
  );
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
    getLayoutProps: (windowStart) => {
      const end = windowEnd(windowStart, 7);
      return {
        overrideTitle: formatRange(windowStart, end),
        overrideTitleTarget: todayDenseUrl(),
      };
    },
    getDateRange: (windowStart) => ({
      from: windowStart,
      to: windowEnd(windowStart, 7),
    }),
    render: ({ cols, nextCols, weekStartDate: windowStart, renderCol }) => {
      const endStr = windowEnd(windowStart, 7);

      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const currentDays = cols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
      const nextWeekInbox = cols.find((c) => c.id === "next-week") ?? null;
      const nextDays = nextCols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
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
    getLayoutProps: (windowStart) => {
      const end = windowEnd(windowStart, 5);
      return {
        overrideTitle: formatRange(windowStart, end),
        overrideTitleTarget: todayDenseUrl(),
      };
    },
    getDateRange: (windowStart) => ({
      from: windowStart,
      to: windowEnd(windowStart, 5),
    }),
    render: ({ cols, nextCols, weekStartDate: windowStart, renderCol }) => {
      const endStr = windowEnd(windowStart, 5);
      const nextMonWithin5 = nextMondayWithinDays(windowStart, 5);

      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const nextWeekInbox = cols.find((c) => c.id === "next-week") ?? null;
      const currentDays = cols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
      const nextDays = nextCols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);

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
    getLayoutProps: (windowStart) => {
      const end = windowEnd(windowStart, 7);
      return {
        overrideTitle: formatRange(windowStart, end),
        overrideTitleTarget: todayDenseUrl(),
      };
    },
    getDateRange: (windowStart) => ({
      from: windowStart,
      to: windowEnd(windowStart, 7),
    }),
    render: ({ cols, nextCols, weekStartDate: windowStart, pdfSrc, renderCol }) => {
      const endStr = windowEnd(windowStart, 7);

      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const nextWeekInbox = nextCols.length > 0 ? (cols.find((c) => c.id === "next-week") ?? null) : null;
      const currentDays = cols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
      const nextDays = nextCols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);

      const allCols = [
        ...currentDays,
        ...(nextWeekInbox ? [nextWeekInbox] : []),
        ...nextDays,
      ];
      const mainCols = allCols.slice(0, 3);
      const condensedCols = allCols.slice(3);

      return (
        <>
          {inboxCol && (
            <div className="flex-1 min-w-0 h-full min-h-0">
              {renderCol(inboxCol)}
            </div>
          )}
          {mainCols.map((col) => (
            <div key={col.id} className="flex-1 min-w-0 h-full min-h-0">
              {renderCol(col)}
            </div>
          ))}
          <div className="flex-1 min-w-0 h-full flex flex-col gap-2 min-h-0 overflow-y-auto">
            {condensedCols.map((col) => (
              <CondensedCol key={col.id} col={col} renderCol={renderCol} />
            ))}
          </div>
          {pdfSrc && (
            <iframe
              src={pdfSrc}
              className="[flex:2] min-w-0 h-full min-h-0 border-none"
              title="Weekly worksheet PDF"
            />
          )}
        </>
      );
    },
  },
  {
    id: "dense-legacy",
    label: "Dense (Legacy)",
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
          {pdfSrc && (
            <iframe
              src={pdfSrc}
              className="[flex:2] min-w-0 h-full min-h-0 border-none"
              title="Weekly worksheet PDF"
            />
          )}
        </>
      );
    },
  },
];
