import { useQuery } from "@tanstack/react-query";
import type { ReactNode } from "react";
import { fetchAppSettings } from "../api/config";
import { logicalTodayIso } from "../lib/dateNav";

export function useDayStatus(dateStr: string | undefined) {
  const { data: appSettings = {} } = useQuery({ queryKey: ["app-settings"], queryFn: fetchAppSettings });
  const cutoffHour = parseInt(appSettings["day_cutoff_hour"] ?? "3", 10);
  const today = logicalTodayIso(cutoffHour);
  return {
    isPast: !!dateStr && dateStr < today,
    isToday: dateStr === today,
  };
}

export function WeekDayColumn({
  header,
  subHeader,
  date,
  dimmed,
  onLabelClick,
  tags,
  appliedTags,
  layoutPinnedMismatch,
  hiddenGatingTags,
  children,
}: {
  header: string;
  subHeader?: string;
  date?: string;
  dimmed?: boolean;
  onLabelClick?: () => void;
  tags?: string[];
  appliedTags?: string[];
  layoutPinnedMismatch?: boolean;
  hiddenGatingTags?: string[];
  children: ReactNode;
}) {
  const { isPast, isToday } = useDayStatus(date);
  const customTags = tags?.filter((t) => t.length > 0) ?? [];
  const derived = appliedTags?.filter((t) => t.length > 0) ?? [];
  const hiddenGatingSet = new Set(hiddenGatingTags ?? []);
  const hasTags =
    customTags.length > 0 || derived.length > 0 || layoutPinnedMismatch;

  return (
    <div
      className={`group relative flex flex-col border rounded-lg flex-1 min-w-0 min-h-0
        ${isToday ? "border-base-content/40" : "border-base-300"}
        ${(dimmed ?? isPast) ? "opacity-40" : ""}`}
    >
      {/* biome-ignore lint/a11y/useSemanticElements: dnd-kit requires a div as the droppable container; role="button" provides equivalent accessibility */}
      <div
        role="button"
        tabIndex={0}
        className={`border-b shrink-0
          ${isToday ? "border-base-content/40" : "border-base-300"}
          ${onLabelClick ? "cursor-pointer hover:bg-base-200/40" : ""}`}
        onClick={onLabelClick}
        onKeyDown={(e) => {
          if ((e.key === "Enter" || e.key === " ") && onLabelClick)
            onLabelClick();
        }}
      >
        <div className="flex items-center gap-2 px-3 py-2">
          <span className="font-libertinus-sans font-bold text-base flex-1 flex items-baseline">
            <span className="flex-1 text-center">{header}</span>
            {subHeader && (
              <span className="text-xs font-normal text-base-content/35">
                {subHeader}
              </span>
            )}
          </span>
        </div>
        {hasTags && (
          <div
            className={`px-3 pb-2 border-t ${isToday ? "border-base-content/40" : "border-base-300"}`}
          >
            <div className="flex flex-wrap items-start content-start gap-1 pt-2 min-h-[3.25rem]">
              {customTags.map((t) => (
                <span
                  key={t}
                  className={`inline-flex items-center px-1 py-px rounded border text-[10px] font-libertinus-sans whitespace-nowrap [hyphens:none] ${hiddenGatingSet.has(t) ? "bg-error/10 border-error/50 text-error" : "bg-base-200 border-base-300 text-base-content/50"}`}
                >
                  {t}
                </span>
              ))}
              {derived.map((t) => (
                <span
                  key={t}
                  className="inline-flex items-center px-1 py-px rounded border border-dashed text-[10px] font-libertinus-sans border-base-300 text-base-content/35 whitespace-nowrap [hyphens:none]"
                >
                  {t}
                </span>
              ))}
              {layoutPinnedMismatch && (
                <span className="inline-flex items-center px-1 py-px rounded border text-[10px] font-libertinus-sans bg-error/10 border-error/50 text-error whitespace-nowrap [hyphens:none]">
                  layout-pinned
                </span>
              )}
            </div>
          </div>
        )}
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">{children}</div>
    </div>
  );
}
