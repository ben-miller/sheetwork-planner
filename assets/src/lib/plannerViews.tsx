import type { ReactNode } from "react";
import type { DayCol } from "./buildCols";

export type PlannerView = {
  id: string;
  label: string;
  render: (args: {
    cols: DayCol[];
    pdfSrc: string;
    renderCol: (col: DayCol) => ReactNode;
  }) => ReactNode;
};

export const PLANNER_VIEWS: PlannerView[] = [
  {
    id: "classic",
    label: "Classic",
    render: ({ cols, renderCol }) => <>{cols.map((col) => renderCol(col))}</>,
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
