import { useParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { fetchWeek } from '../api/weeks'
import WeekLayout from '../components/WeekLayout'

function usePdfTimestamp() {
  const [t, setT] = useState(Date.now)

  useEffect(() => {
    import('phoenix').then(({ Socket }) => {
      const socket = new Socket('/socket', {})
      socket.connect()
      const channel = socket.channel('file_watcher:updates', {})
      channel.on('changed', () => setT(Date.now()))
      channel.join()
      return () => { channel.leave(); socket.disconnect() }
    }).catch(() => {})
  }, [])

  return t
}

export default function WeekWorksheetPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const t = usePdfTimestamp()
  const queryClient = useQueryClient()

  const { data: week } = useQuery({
    queryKey: ['weeks', startDate],
    queryFn: () => fetchWeek(startDate!),
    enabled: !!startDate,
  })

  useEffect(() => {
    queryClient.invalidateQueries({ queryKey: ['weeks', startDate] })
  }, [t, startDate, queryClient])

  const pdfSrc = startDate ? `/worksheets/weekly/week-${startDate}?t=${t}` : ''

  return (
    <WeekLayout>
      <div className="grid grid-cols-[3fr_2fr] h-full overflow-hidden">
        <div className="border-r border-base-300" />
        <div className="overflow-hidden">
          <iframe src={pdfSrc} className="w-full h-full border-none" title="Weekly worksheet PDF" />
        </div>
      </div>
    </WeekLayout>
  )
}
