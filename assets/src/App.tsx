import { useQuery } from "@tanstack/react-query";
import { BrowserRouter, Navigate, Route, Routes } from "react-router-dom";
import { fetchCurrentWeek } from "./api/weeks";
import AdminPage from "./pages/AdminPage";
import AgendaPage from "./pages/AgendaPage";
import DocumentEditorPage from "./pages/DocumentEditorPage";
import DocumentsPage from "./pages/DocumentsPage";
import TemplatePage from "./pages/TemplatePage";
import WeekColumnsPage from "./pages/WeekColumnsPage";
import WeekWorksheetPage from "./pages/WeekWorksheetPage";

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
      <Routes>
        <Route path="/" element={<CurrentWeekRedirect />} />
        <Route path="/week/:startDate/agenda" element={<AgendaPage />} />
        <Route path="/week/:startDate/planner" element={<WeekColumnsPage />} />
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
        <Route path="/documents" element={<DocumentsPage />} />
        <Route path="/documents/:id" element={<DocumentEditorPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </BrowserRouter>
  );
}
