import { useQuery } from "@tanstack/react-query";
import { LogOut, Settings } from "lucide-react";
import type { ReactNode } from "react";
import { Link, useLocation, useParams } from "react-router-dom";
import { fetchAppSettings } from "../api/config";
import { addDays, isoFromYMD, logicalTodayIso, mondayOfIso, sundayOfIso, ymdFromIso } from "../lib/dateNav";

interface Props {
  children: ReactNode;
  actions?: ReactNode;
  overrideTitle?: string;
  disableNav?: boolean;
  className?: string;
}

const SUBTABS = new Set(["agenda", "document", "template", "admin"]);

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

export default function WeekLayout({ children, actions, overrideTitle, disableNav, className }: Props) {
  const { year, month, day } = useParams<{ year: string; month: string; day: string }>();
  const location = useLocation();

  const pathParts = location.pathname.split("/");
  const viewSegment = pathParts[2]; // 'week', 'dense', '5days', '7days'
  const isWeekView = viewSegment === "week";
  const lastPart = pathParts[pathParts.length - 1];
  const subTab = SUBTABS.has(lastPart) ? lastPart : "columns";

  const isoDate = year && month && day ? isoFromYMD(year, month, day) : "";

  const { data: appSettings = {} } = useQuery({
    queryKey: ["app-settings"],
    queryFn: fetchAppSettings,
  });

  const showClassicTab = appSettings["show_classic_tab"] === "true";
  const show7DaysTab = appSettings["show_7days_tab"] === "true";
  const show5DaysTab = appSettings["show_5days_tab"] === "true";
  const showAgendaTab = appSettings["show_agenda_tab"] === "true";
  const showDocumentTab = appSettings["show_worksheet_tab"] === "true";
  const showStructureTab = appSettings["show_structure_tab"] === "true";
  const weekStartDay = appSettings["week_start_day"] ?? "monday";
  const cutoffHour = parseInt(appSettings["day_cutoff_hour"] ?? "3", 10);
  const todayWeekStart = weekStartDay === "sunday"
    ? sundayOfIso(logicalTodayIso(cutoffHour))
    : mondayOfIso(logicalTodayIso(cutoffHour));

  if (!isoDate) return null;

  // ── Navigation URLs ──────────────────────────────────────────────────────────

  let prevUrl: string | null = null;
  let nextUrl: string | null = null;
  let defaultTitle = "";
  let titleUrl = "";

  if (isWeekView) {
    const subTabSuffix = subTab !== "columns" ? `/${subTab}` : "";
    prevUrl = `/planner/week/${ymdFromIso(addDays(isoDate, -7))}${subTabSuffix}`;
    nextUrl = `/planner/week/${ymdFromIso(addDays(isoDate, 7))}${subTabSuffix}`;
    defaultTitle = formatWeekRange(isoDate, addDays(isoDate, 6));
    titleUrl = `/planner/week/${ymdFromIso(todayWeekStart)}${subTabSuffix}`;
  } else {
    const n = viewSegment === "5days" ? 5 : 7;
    prevUrl = `/planner/${viewSegment}/${ymdFromIso(addDays(isoDate, -n))}`;
    nextUrl = `/planner/${viewSegment}/${ymdFromIso(addDays(isoDate, n))}`;
    titleUrl = `/planner/${viewSegment}/${ymdFromIso(logicalTodayIso(cutoffHour))}`;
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
    <div className={`h-screen flex flex-col${className ? ` ${className}` : ""}`}>
      <header className="bg-white/40 backdrop-blur-md border-b border-base-300 px-4 py-2 flex items-center shrink-0 relative">
        <Link to={`/planner/dense/${ymdFromIso(logicalTodayIso(cutoffHour))}`} className="text-2xl font-libertinus-sans hover:opacity-70 transition-opacity">
          <span className="text-base-content font-bold">Sheetwork</span>
          <span className="text-base-content/30 mx-1.5">|</span>
          <span className="text-base-content/50">Weekly</span>
        </Link>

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
            <Link to={`/planner/dense/${ymdFromIso(logicalTodayIso(cutoffHour))}`} className={viewTabClass("dense")}>
              Planner
            </Link>
            {show7DaysTab && (
              <Link to={`/planner/7days/${ymdFromIso(logicalTodayIso(cutoffHour))}`} className={viewTabClass("7days")}>
                7 Days
              </Link>
            )}
            {show5DaysTab && (
              <Link to={`/planner/5days/${ymdFromIso(logicalTodayIso(cutoffHour))}`} className={viewTabClass("5days")}>
                5 Days
              </Link>
            )}
            {showAgendaTab && (
              <Link to={`/planner/week/${wk}/agenda`} className={tabClass("agenda")}>
                Agenda
              </Link>
            )}
            {showDocumentTab && (
              <Link to={`/planner/week/${wk}/document`} className={tabClass("document")}>
                Document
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
          <button
            type="button"
            title="Log out"
            onClick={() => { window.location.href = "/users/log-out"; }}
            className="ml-2 text-base-content/40 hover:text-base-content transition-colors"
          >
            <LogOut size={16} />
          </button>
        </div>
      </header>

      <main className="flex-1 min-h-0 overflow-y-auto">{children}</main>
    </div>
  );
}
