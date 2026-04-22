import { useState, useRef, useCallback } from "react";
import type { ReactNode } from "react";
import { ChevronLeft, ChevronRight } from "lucide-react";
import type { DayCol } from "./buildCols";

export type PlannerViewLayoutProps = {
  overrideTitle?: string;
  disableNav?: boolean;
};

export type PlannerView = {
  id: string;
  label: string;
  /** When true, columns fill the viewport height (dense layout). When false/absent, columns size to content. */
  fullHeight?: boolean;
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

// ── CondensedCol ─────────────────────────────────────────────────────────────
// Renders a day column in compact form: first slot only, no tag badges.

function CondensedCol({ col, renderCol }: { col: DayCol; renderCol: (col: DayCol) => ReactNode }) {
  const displayCol = { ...col, slots: col.slots.slice(0, 1), customTags: [], appliedTags: [], layoutPinnedMismatch: false, hiddenGatingTags: [] };
  return <div className="shrink-0">{renderCol(displayCol)}</div>;
}

// ── DenseViewLayout ───────────────────────────────────────────────────────────
// Stateful component so the PDF toggle can use local state.

type DenseViewArgs = {
  cols: DayCol[];
  nextCols: DayCol[];
  pdfSrc: string;
  weekStartDate: string;
  renderCol: (col: DayCol) => ReactNode;
};

function DenseViewLayout({ cols, nextCols, weekStartDate: windowStart, pdfSrc, renderCol }: DenseViewArgs) {
  const [pdfOpen, setPdfOpen] = useState(() => localStorage.getItem("dense:pdfOpen") !== "false");
  const effectivePdfSrc = pdfOpen ? pdfSrc : "";

  // ── PDF sizing ────────────────────────────────────────────────────────────
  // CSS % heights inside nested flex+overflow containers resolve unreliably.
  // Measure the pane's actual pixel height with a ResizeObserver and pass it
  // as an explicit inline style so the viewer's clientHeight is correct when
  // it computes its page-fit scale.
  const roRef = useRef<ResizeObserver | null>(null);
  const [paneHeight, setPaneHeight] = useState(600);

  // Callback ref so the observer re-attaches whenever the pane mounts/unmounts.
  const paneRef = useCallback((node: HTMLDivElement | null) => {
    roRef.current?.disconnect();
    roRef.current = null;
    if (!node) return;
    roRef.current = new ResizeObserver(([entry]) => {
      setPaneHeight(entry.contentRect.height);
    });
    roRef.current.observe(node);
  }, []);

  const iframeHeight = Math.max(Math.floor(paneHeight) - 1, 600);

  const endStr = windowEnd(windowStart, 7);
  const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
  const nextWeekInbox = cols.find((c) => c.id === "next-week") ?? null;
  const currentDays = cols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
  const nextDays = nextCols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
  const allCols = [...currentDays, ...(nextWeekInbox ? [nextWeekInbox] : []), ...nextDays];

  // Layout algorithm: 8 fractional units total.
  // PDF = 3 units, left col = 1 unit. Remaining units = full-width day columns.
  // Overflow columns stack vertically (condensed) in the last unit.
  // nextDays may be non-empty when today's 7-day window extends into the next calendar week (e.g. window starts on Sunday).
  const TOTAL_UNITS = 8;
  const pdfUnits = effectivePdfSrc ? 3 : 0;
  const availableForDays = TOTAL_UNITS - 1 - pdfUnits;
  const mainCount = allCols.length <= availableForDays ? allCols.length : availableForDays - 1;
  const dayCols = allCols.slice(0, mainCount);
  const stackedCols = allCols.slice(mainCount);

  return (
    <div className="flex flex-1 h-full min-h-0 gap-2">
      <div className="flex-1 min-w-0 h-full flex flex-col gap-2 min-h-0 overflow-y-auto">
        {inboxCol && <div className="shrink-0">{renderCol(inboxCol)}</div>}
      </div>
      {dayCols.map((col) => (
        <div key={col.id} className="flex-1 min-w-0 h-full min-h-0 flex flex-col gap-2">
          <div className="flex-1 min-h-0">{renderCol(col)}</div>
        </div>
      ))}
      {stackedCols.length > 0 && (
        <div className="flex-1 min-w-0 h-full flex flex-col gap-2 min-h-0 overflow-y-auto">
          {stackedCols.map((col) => (
            <CondensedCol key={col.id} col={col} renderCol={renderCol} />
          ))}
        </div>
      )}
      {pdfSrc && pdfOpen && (
        <div ref={paneRef} className="[flex:3] min-w-0 h-full min-h-0 px-2">
          <iframe
            src={effectivePdfSrc}
            style={{ height: iframeHeight }}
            className="w-full border-none block"
            title="Weekly worksheet PDF"
          />
        </div>
      )}
      {pdfSrc && (
        <button
          type="button"
          onClick={() => setPdfOpen((v) => { const next = !v; localStorage.setItem("dense:pdfOpen", String(next)); return next; })}
          className="absolute top-[40%] -translate-y-1/2 right-[5px] z-10 rounded p-1 bg-base-200 hover:bg-base-300 shadow text-base-content/60 hover:text-base-content transition-colors"
          title={pdfOpen ? "Hide PDF" : "Show PDF"}
        >
          {pdfOpen ? <ChevronRight size={16} /> : <ChevronLeft size={16} />}
        </button>
      )}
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
      };
    },
    getDateRange: (windowStart) => ({
      from: windowStart,
      to: windowEnd(windowStart, 7),
    }),
    render: ({ cols, nextCols, weekStartDate: windowStart, renderCol }) => {
      const endStr = windowEnd(windowStart, 7);

      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const nextWeekInbox = cols.find((c) => c.id === "next-week") ?? null;
      const currentDays = cols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
      const nextDays = nextCols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);

      return (
        <>
          {inboxCol && renderCol(inboxCol)}
          {currentDays.map((col) => renderCol(col))}
          {nextWeekInbox && renderCol(nextWeekInbox)}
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
      };
    },
    getDateRange: (windowStart) => ({
      from: windowStart,
      to: windowEnd(windowStart, 5),
    }),
    render: ({ cols, nextCols, weekStartDate: windowStart, renderCol }) => {
      const endStr = windowEnd(windowStart, 5);

      const inboxCol = cols.find((c) => c.id === "inbox") ?? null;
      const nextWeekInbox = cols.find((c) => c.id === "next-week") ?? null;
      const currentDays = cols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);
      const nextDays = nextCols.filter((c) => c.date != null && c.date >= windowStart && c.date <= endStr);

      return (
        <>
          {inboxCol && renderCol(inboxCol)}
          {currentDays.map((col) => renderCol(col))}
          {nextWeekInbox && renderCol(nextWeekInbox)}
          {nextDays.map((col) => renderCol(col))}
        </>
      );
    },
  },
  {
    id: "dense",
    label: "Planner",
    fullHeight: true,
    getLayoutProps: (windowStart) => {
      const end = windowEnd(windowStart, 7);
      return {
        overrideTitle: formatRange(windowStart, end),
        disableNav: true,
      };
    },
    getDateRange: (windowStart) => ({
      from: windowStart,
      to: windowEnd(windowStart, 7),
    }),
    render: (args) => <DenseViewLayout {...args} />,
  },
  {
    id: "dense-legacy",
    label: "Dense (Legacy)",
    fullHeight: true,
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
