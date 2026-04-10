import { useQuery } from "@tanstack/react-query";
import { useEffect, useState } from "react";
import { BrowserRouter, Navigate, Route, Routes, useParams } from "react-router-dom";
import { fetchCurrentWeek } from "./api/weeks";
import { ErrorBoundary } from "./components/ErrorBoundary";
import AdminPage from "./pages/AdminPage";
import AgendaPage from "./pages/AgendaPage";
import TemplatePage from "./pages/TemplatePage";
import WeekColumnsPage from "./pages/WeekColumnsPage";
import WeekWorksheetPage from "./pages/WeekWorksheetPage";

function PlannerRoute() {
  const { startDate } = useParams<{ startDate: string }>();
  const [mounted, setMounted] = useState<string[]>(() => (startDate ? [startDate] : []));

  useEffect(() => {
    if (startDate && !mounted.includes(startDate)) {
      setMounted((prev) => [...prev, startDate]);
    }
  }, [startDate]);

  return (
    <>
      {mounted.map((date) => (
        <div key={date} className={date === startDate ? "contents" : "hidden"}>
          <WeekColumnsPage startDateOverride={date} />
        </div>
      ))}
    </>
  );
}

function CurrentWeekRedirect() {
  const { data, isLoading, isError } = useQuery({
    queryKey: ["weeks", "current"],
    queryFn: fetchCurrentWeek,
  });

  if (isLoading) {
    return (
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          height: "100vh",
          fontFamily: "monospace",
        }}
      >
        Loading...
      </div>
    );
  }

  if (isError || !data) {
    return (
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          height: "100vh",
          fontFamily: "monospace",
        }}
      >
        No current week found.
      </div>
    );
  }

  return <Navigate to={`/week/${data.start_date}/agenda`} replace />;
}

export default function App() {
  return (
    <BrowserRouter>
      <ErrorBoundary>
      <Routes>
        <Route path="/" element={<CurrentWeekRedirect />} />
        <Route path="/week/:startDate/agenda" element={<AgendaPage />} />
        <Route path="/week/:startDate/planner" element={<PlannerRoute />} />
        <Route
          path="/week/:startDate/worksheet"
          element={<WeekWorksheetPage />}
        />
        <Route
          path="/week/:startDate/columns"
          element={<Navigate to="../planner" replace />}
        />
        <Route path="/week/:startDate/admin" element={<AdminPage />} />
        <Route path="/week/:startDate/template" element={<TemplatePage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
      </ErrorBoundary>
    </BrowserRouter>
  );
}
