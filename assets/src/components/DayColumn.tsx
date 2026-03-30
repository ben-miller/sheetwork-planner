import type { ReactNode } from "react";

export function DayColumn({
  header,
  subHeader,
  onLabelClick,
  children,
}: {
  header: string;
  subHeader: string;
  onLabelClick?: () => void;
  children: ReactNode;
}) {
  return (
    <div className="group relative flex flex-col border border-base-300 rounded-lg flex-1 min-w-0">
      <div className="flex items-center gap-2 px-3 py-2 border-b border-base-300 shrink-0">
        <button
          type="button"
          className={`font-libertinus-sans font-bold text-base flex-1 flex items-baseline bg-transparent border-0 p-0 text-left ${onLabelClick ? "cursor-pointer hover:text-base-content/70" : "cursor-default"}`}
          onClick={onLabelClick}
          onKeyDown={
            onLabelClick
              ? (e) => {
                  if (e.key === "Enter" || e.key === " ") onLabelClick();
                }
              : undefined
          }
          tabIndex={onLabelClick ? 0 : -1}
        >
          <span className="flex-1 text-center">{header}</span>
          <span className="text-xs font-normal text-base-content/35">
            {subHeader}
          </span>
        </button>
      </div>
      <div className="flex-1 overflow-y-auto no-scrollbar p-2">{children}</div>
    </div>
  );
}
