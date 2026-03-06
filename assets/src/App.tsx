import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { fetchCurrentWeek } from './api/weeks'
import WeekOverviewPage from './pages/WeekOverviewPage'
import WeekPlannerPage from './pages/WeekPlannerPage'
import WeekWorksheetPage from './pages/WeekWorksheetPage'
import WeekColumnsPage from './pages/WeekColumnsPage'

function CurrentWeekRedirect() {
  const { data, isLoading, isError } = useQuery({
    queryKey: ['weeks', 'current'],
    queryFn: fetchCurrentWeek,
  })

  if (isLoading) {
    return (
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', height: '100vh', fontFamily: 'monospace' }}>
        Loading...
      </div>
    )
  }

  if (isError || !data) {
    return (
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', height: '100vh', fontFamily: 'monospace' }}>
        No current week found.
      </div>
    )
  }

  return <Navigate to={`/week/${data.start_date}/overview`} replace />
}

export default function App() {
  return (
    <BrowserRouter>
      <Routes>
        <Route path="/" element={<CurrentWeekRedirect />} />
        <Route path="/week/:startDate/overview" element={<WeekOverviewPage />} />
        <Route path="/week/:startDate/planner" element={<WeekPlannerPage />} />
        <Route path="/week/:startDate/worksheet" element={<WeekWorksheetPage />} />
        <Route path="/week/:startDate/columns" element={<WeekColumnsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </BrowserRouter>
  )
}
