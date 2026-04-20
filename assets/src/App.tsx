import { useEffect, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { BrowserRouter, Navigate, Route, Routes, useLocation, useParams } from "react-router-dom";
import { ErrorBoundary } from "./components/ErrorBoundary";
import AdminPage from "./pages/AdminPage";
import AgendaPage from "./pages/AgendaPage";
import LandingPage from "./pages/LandingPage";
import LoginPage from "./pages/LoginPage";
import RegisterPage from "./pages/RegisterPage";
import TemplatePage from "./pages/TemplatePage";
import WeekColumnsPage from "./pages/WeekColumnsPage";
import WeekWorksheetPage from "./pages/WeekWorksheetPage";
import { fetchAppSettings } from "./api/config";
import { fetchCurrentUser } from "./api/auth";
import { isoFromYMD, logicalTodayIso, VIEW_SEGMENT_TO_ID, ymdFromIso } from "./lib/dateNav";

function TodayRedirect() {
  const { data: appSettings = {} } = useQuery({ queryKey: ["app-settings"], queryFn: fetchAppSettings });
  const cutoffHour = parseInt(appSettings["day_cutoff_hour"] ?? "3", 10);
  const today = logicalTodayIso(cutoffHour);
  return <Navigate to={`/planner/dense/${ymdFromIso(today)}`} replace />;
}

function RootRoute() {
  const { data: me, isLoading } = useQuery({ queryKey: ["me"], queryFn: fetchCurrentUser });
  if (isLoading) return null;
  return me?.user ? <TodayRedirect /> : <LandingPage />;
}

function PlannerRoute() {
  const { year, month, day } = useParams<{ year: string; month: string; day: string }>();
  const location = useLocation();

  const viewSegment = location.pathname.split("/")[2];
  const viewId = VIEW_SEGMENT_TO_ID[viewSegment] ?? "dense";
  const isoDate = isoFromYMD(year!, month!, day!);
  const key = `${viewId}|${isoDate}`;

  const [mounted, setMounted] = useState<string[]>([key]);

  useEffect(() => {
    if (!mounted.includes(key)) {
      setMounted((prev) => [...prev, key]);
    }
  }, [key, mounted]);

  return (
    <>
      {mounted.map((k) => {
        const pipeIdx = k.indexOf("|");
        const kViewId = k.slice(0, pipeIdx);
        const kIsoDate = k.slice(pipeIdx + 1);
        return (
          <div key={k} className={k === key ? "contents" : "hidden"}>
            <WeekColumnsPage viewId={kViewId} windowStart={kIsoDate} />
          </div>
        );
      })}
    </>
  );
}

export default function App() {
  return (
    <BrowserRouter>
      <ErrorBoundary>
        <Routes>
          <Route path="/" element={<RootRoute />} />
          {/* Auth pages */}
          <Route path="/users/log-in" element={<LoginPage />} />
          <Route path="/users/log-in/:token" element={<LoginPage />} />
          <Route path="/users/register" element={<RegisterPage />} />
          {/* Rolling window views */}
          <Route path="/planner/dense/:year/:month/:day" element={<PlannerRoute />} />
          <Route path="/planner/7days/:year/:month/:day" element={<PlannerRoute />} />
          <Route path="/planner/5days/:year/:month/:day" element={<PlannerRoute />} />
          {/* Week view + sub-tabs */}
          <Route path="/planner/week/:year/:month/:day" element={<PlannerRoute />} />
          <Route path="/planner/week/:year/:month/:day/agenda" element={<AgendaPage />} />
          <Route path="/planner/week/:year/:month/:day/document" element={<WeekWorksheetPage />} />
          <Route path="/planner/week/:year/:month/:day/template" element={<TemplatePage />} />
          <Route path="/planner/week/:year/:month/:day/admin" element={<AdminPage />} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </ErrorBoundary>
    </BrowserRouter>
  );
}
