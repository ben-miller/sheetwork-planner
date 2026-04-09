import { useQuery } from "@tanstack/react-query";
import { Settings } from "lucide-react";
import type { ReactNode } from "react";
import { Link, useLocation, useParams } from "react-router-dom";
import { fetchAppSettings } from "../api/config";
import { fetchWeeks } from "../api/weeks";

interface Props {
  children: ReactNode;
  actions?: ReactNode;
  tabsPrefix?: ReactNode;
  overrideTitle?: string;
  overrideTitleTarget?: string;
  disableNav?: boolean;
}

function formatWeekRange(start: string, end: string): string {
  const s = new Date(start + "T00:00:00");
  const e = new Date(end + "T00:00:00");
  const months = [
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec",
  ];
  if (s.getMonth() === e.getMonth()) {
    return `${months[s.getMonth()]} ${s.getDate()}–${e.getDate()}`;
  }
  return `${months[s.getMonth()]} ${s.getDate()} – ${months[e.getMonth()]} ${e.getDate()}`;
}

export default function WeekLayout({ children, actions, tabsPrefix, overrideTitle, overrideTitleTarget, disableNav }: Props) {
  const { startDate } = useParams<{ startDate: string }>();
  const location = useLocation();

  const { data: weeks } = useQuery({
    queryKey: ["weeks"],
    queryFn: fetchWeeks,
  });

  const { data: appSettings = {} } = useQuery({
    queryKey: ["app-settings"],
    queryFn: fetchAppSettings,
  });

  const showStructureTab = appSettings["show_structure_tab"] === "true";

  if (!startDate) return null;

  const tab = location.pathname.endsWith("/agenda")
    ? "agenda"
    : location.pathname.endsWith("/planner")
      ? "planner"
      : location.pathname.endsWith("/template")
        ? "template"
        : location.pathname.endsWith("/worksheet")
          ? "worksheet"
          : location.pathname.endsWith("/columns")
            ? "columns"
            : location.pathname.endsWith("/admin")
              ? "admin"
              : "agenda";

  const tabClass = (t: string) =>
    `inline-flex items-center px-3 py-1.5 text-lg rounded font-medium font-libertinus-sans transition-colors ${
      tab === t
        ? "bg-base-content/10 text-base-content"
        : "text-base-content/50 hover:text-base-content"
    }`;

  const today = new Date().toISOString().slice(0, 10);
  const currentWeekStart =
    (weeks ?? []).find((w) => w.start_date <= today && w.end_date >= today)
      ?.start_date ?? null;

  // Find prev/next from DB week list (sorted ascending by start_date)
  const sorted = [...(weeks ?? [])].sort((a, b) =>
    a.start_date.localeCompare(b.start_date),
  );
  const idx = sorted.findIndex((w) => w.start_date === startDate);
  const current = sorted[idx];
  const prevWeek = idx > 0 ? sorted[idx - 1] : null;
  const nextWeek =
    idx !== -1 && idx < sorted.length - 1 ? sorted[idx + 1] : null;

  const endDate = current?.end_date ?? startDate;

  const navLink = (target: typeof prevWeek, label: string) =>
    target && !disableNav ? (
      <Link
        to={`/week/${target.start_date}/${tab}`}
        className="text-base-content/50 hover:text-base-content px-1"
      >
        {label}
      </Link>
    ) : (
      <span className="text-base-content/20 px-1 cursor-default">{label}</span>
    );

  return (
    <div className="h-screen flex flex-col">
      <header className="border-b border-base-300 bg-base-200 px-4 py-2 flex items-center shrink-0 relative">
        <span className="text-2xl font-libertinus-sans">
          <span className="text-base-content font-bold">Sheetwork</span>
          <span className="text-base-content/30 mx-1.5">|</span>
          <span className="text-base-content/50">Weekly</span>
        </span>

        <div className="absolute left-1/2 -translate-x-1/2 w-64 flex items-center justify-between text-lg font-libertinus-sans">
          {navLink(prevWeek, "◄")}
          {overrideTitle ? (
            overrideTitleTarget ? (
              <Link
                to={`/week/${overrideTitleTarget}/${tab}`}
                className="font-medium hover:text-base-content/70 transition-colors"
              >
                {overrideTitle}
              </Link>
            ) : (
              <span className="font-medium">{overrideTitle}</span>
            )
          ) : (
            <Link
              to={currentWeekStart ? `/week/${currentWeekStart}/${tab}` : "/"}
              className="font-medium hover:text-base-content/70 transition-colors"
            >
              {formatWeekRange(startDate, endDate)}
            </Link>
          )}
          {actions && <div className="flex items-center gap-1">{actions}</div>}
          {navLink(nextWeek, "►")}
        </div>

        <div className="ml-auto flex items-center gap-2">
        {tabsPrefix}
        <nav className="flex gap-1">
          <Link to={`/week/${startDate}/agenda`} className={tabClass("agenda")}>
            Agenda
          </Link>
          <Link
            to={`/week/${startDate}/planner`}
            className={tabClass("planner")}
          >
            Planner
          </Link>
          <Link
            to={`/week/${startDate}/worksheet`}
            className={tabClass("worksheet")}
          >
            Worksheet
          </Link>
          {showStructureTab && (
            <Link
              to={`/week/${startDate}/template`}
              className={tabClass("template")}
            >
              Structure
            </Link>
          )}
          <Link to={`/week/${startDate}/admin`} className={tabClass("admin")}>
            <Settings size={16} />
          </Link>
        </nav>
        </div>
      </header>

      <main className="flex-1 min-h-0 overflow-hidden">{children}</main>
    </div>
  );
}
