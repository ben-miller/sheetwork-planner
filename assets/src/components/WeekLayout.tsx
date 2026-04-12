import { useQuery } from "@tanstack/react-query";
import { Settings } from "lucide-react";
import type { ReactNode } from "react";
import { Link, useLocation, useParams } from "react-router-dom";
import { fetchAppSettings } from "../api/config";
import { fetchWeeks } from "../api/weeks";
import { addDays, isoFromYMD, mondayOfIso, sundayOfIso, todayIso, ymdFromIso } from "../lib/dateNav";

interface Props {
  children: ReactNode;
  actions?: ReactNode;
  overrideTitle?: string;
  disableNav?: boolean;
}

const SUBTABS = new Set(["agenda", "worksheet", "template", "admin"]);

function formatWeekRange(start: string, end: string): string {
  const s = new Date(start + "T00:00:00");
  const e = new Date(end + "T00:00:00");
  const months = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun",
    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
  ];
  if (s.getMonth() === e.getMonth()) {
    return `${months[s.getMonth()]} ${s.getDate()}–${e.getDate()}`;
  }
  return `${months[s.getMonth()]} ${s.getDate()} – ${months[e.getMonth()]} ${e.getDate()}`;
}

export default function WeekLayout({ children, actions, overrideTitle, disableNav }: Props) {
  const { year, month, day } = useParams<{ year: string; month: string; day: string }>();
  const location = useLocation();

  const pathParts = location.pathname.split("/");
  const viewSegment = pathParts[2]; // 'week', 'dense', '5days', '7days'
  const isWeekView = viewSegment === "week";
  const lastPart = pathParts[pathParts.length - 1];
  const subTab = SUBTABS.has(lastPart) ? lastPart : "columns";

  const isoDate = year && month && day ? isoFromYMD(year, month, day) : "";

  const { data: weeks } = useQuery({
    queryKey: ["weeks"],
    queryFn: fetchWeeks,
    enabled: isWeekView,
  });

  const { data: appSettings = {} } = useQuery({
    queryKey: ["app-settings"],
    queryFn: fetchAppSettings,
  });

  const showClassicTab = appSettings["show_classic_tab"] === "true";
  const showDenseTab = appSettings["show_dense_tab"] === "true";
  const show7DaysTab = appSettings["show_7days_tab"] === "true";
  const show5DaysTab = appSettings["show_5days_tab"] === "true";
  const showAgendaTab = appSettings["show_agenda_tab"] === "true";
  const showWorksheetTab = appSettings["show_worksheet_tab"] === "true";
  const showStructureTab = appSettings["show_structure_tab"] === "true";
  const weekStartDay = appSettings["week_start_day"] ?? "monday";
  const todayWeekStart = weekStartDay === "sunday"
    ? sundayOfIso(todayIso())
    : mondayOfIso(todayIso());

  if (!isoDate) return null;

  // ── Navigation URLs ──────────────────────────────────────────────────────────

  let prevUrl: string | null = null;
  let nextUrl: string | null = null;
  let defaultTitle = "";
  let titleUrl = "";

  if (isWeekView) {
    const sorted = [...(weeks ?? [])].sort((a, b) => a.start_date.localeCompare(b.start_date));
    const idx = sorted.findIndex((w) => w.start_date === isoDate);
    const prevWeek = idx > 0 ? sorted[idx - 1] : null;
    const nextWeek = idx !== -1 && idx < sorted.length - 1 ? sorted[idx + 1] : null;
    const subTabSuffix = subTab !== "columns" ? `/${subTab}` : "";
    prevUrl = prevWeek ? `/planner/week/${ymdFromIso(prevWeek.start_date)}${subTabSuffix}` : null;
    nextUrl = nextWeek ? `/planner/week/${ymdFromIso(nextWeek.start_date)}${subTabSuffix}` : null;

    const endDate = sorted[idx]?.end_date ?? isoDate;
    defaultTitle = formatWeekRange(isoDate, endDate);

    const today = todayIso();
    const currentWeekStart = sorted.find((w) => w.start_date <= today && w.end_date >= today)?.start_date;
    titleUrl = currentWeekStart ? `/planner/week/${ymdFromIso(currentWeekStart)}` : "";
  } else {
    const n = viewSegment === "5days" ? 5 : 7;
    prevUrl = `/planner/${viewSegment}/${ymdFromIso(addDays(isoDate, -n))}`;
    nextUrl = `/planner/${viewSegment}/${ymdFromIso(addDays(isoDate, n))}`;
    titleUrl = `/planner/${viewSegment}/${ymdFromIso(todayIso())}`;
  }

  // ── Tab class ────────────────────────────────────────────────────────────────

  const tabClass = (t: string) =>
    `inline-flex items-center px-3 py-1.5 text-lg rounded font-medium font-libertinus-sans transition-colors ${
      isWeekView && subTab === t
        ? "bg-base-content/10 text-base-content"
        : "text-base-content/50 hover:text-base-content"
    }`;

  const viewTabClass = (seg: string) => {
    const active = seg === "week"
      ? viewSegment === "week" && subTab === "columns"
      : viewSegment === seg;
    return `inline-flex items-center px-3 py-1.5 text-lg rounded font-medium font-libertinus-sans transition-colors ${
      active
        ? "bg-base-content/10 text-base-content"
        : "text-base-content/50 hover:text-base-content"
    }`;
  };

  const navLink = (url: string | null, label: string) =>
    url && !disableNav ? (
      <Link to={url} className="text-base-content/50 hover:text-base-content px-1">
        {label}
      </Link>
    ) : (
      <span className="text-base-content/20 px-1 cursor-default">{label}</span>
    );

  // wk = the week view date for tab links (Monday of the week containing isoDate)
  const wk = ymdFromIso(isWeekView ? isoDate : mondayOfIso(isoDate));

  return (
    <div className="h-screen flex flex-col">
      <header className="border-b border-base-300 bg-base-200 px-4 py-2 flex items-center shrink-0 relative">
        <span className="text-2xl font-libertinus-sans">
          <span className="text-base-content font-bold">Sheetwork</span>
          <span className="text-base-content/30 mx-1.5">|</span>
          <span className="text-base-content/50">Weekly</span>
        </span>

        <div className="absolute left-1/2 -translate-x-1/2 w-64 flex items-center justify-between text-lg font-libertinus-sans">
          {navLink(prevUrl, "◄")}
          {titleUrl ? (
            <Link
              to={titleUrl}
              className="font-medium hover:text-base-content/70 transition-colors"
            >
              {overrideTitle ?? defaultTitle}
            </Link>
          ) : (
            <span className="font-medium">{overrideTitle ?? defaultTitle}</span>
          )}
          {actions && <div className="flex items-center gap-1">{actions}</div>}
          {navLink(nextUrl, "►")}
        </div>

        <div className="ml-auto flex items-center gap-2">
          <nav className="flex gap-1">
            {showClassicTab && (
              <Link to={`/planner/week/${ymdFromIso(todayWeekStart)}`} className={viewTabClass("week")}>
                Classic
              </Link>
            )}
            {showDenseTab && (
              <Link to={`/planner/dense/${ymdFromIso(todayIso())}`} className={viewTabClass("dense")}>
                Dense
              </Link>
            )}
            {show7DaysTab && (
              <Link to={`/planner/7days/${ymdFromIso(todayIso())}`} className={viewTabClass("7days")}>
                7 Days
              </Link>
            )}
            {show5DaysTab && (
              <Link to={`/planner/5days/${ymdFromIso(todayIso())}`} className={viewTabClass("5days")}>
                5 Days
              </Link>
            )}
            {!showClassicTab && (
              <Link to={`/planner/week/${wk}`} className={tabClass("columns")}>
                Planner
              </Link>
            )}
            {showAgendaTab && (
              <Link to={`/planner/week/${wk}/agenda`} className={tabClass("agenda")}>
                Agenda
              </Link>
            )}
            {showWorksheetTab && (
              <Link to={`/planner/week/${wk}/worksheet`} className={tabClass("worksheet")}>
                Worksheet
              </Link>
            )}
            {showStructureTab && (
              <Link to={`/planner/week/${wk}/template`} className={tabClass("template")}>
                Structure
              </Link>
            )}
            <Link to={`/planner/week/${wk}/admin`} className={tabClass("admin")}>
              <Settings size={16} />
            </Link>
          </nav>
        </div>
      </header>

      <main className="flex-1 min-h-0 overflow-hidden">{children}</main>
    </div>
  );
}
