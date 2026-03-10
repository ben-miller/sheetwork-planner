import { useState, useCallback, useRef, useEffect } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { fetchWeeks, createWeek, fetchWeek } from '../api/weeks'
import { fetchDefaultDayTags, saveDefaultDayTags, fetchAllTags, fetchDefaultQuote, saveDefaultQuote } from '../api/config'
import { TagPicker } from '../components/TagPicker'
import WeekLayout from '../components/WeekLayout'

const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

function nextMonday(): string {
  const d = new Date()
  const day = d.getDay()
  const daysUntilMonday = day === 0 ? 1 : 8 - day
  d.setDate(d.getDate() + daysUntilMonday)
  return d.toISOString().slice(0, 10)
}

export default function AdminPage() {
  const { startDate } = useParams<{ startDate: string }>()
  const qc = useQueryClient()
  const { data: weeks } = useQuery({ queryKey: ['weeks'], queryFn: fetchWeeks })
  const { data: defaultTags, isLoading: tagsLoading } = useQuery({ queryKey: ['default-day-tags'], queryFn: fetchDefaultDayTags })
  const { data: defaultQuote } = useQuery({ queryKey: ['default-quote'], queryFn: fetchDefaultQuote })
  const [quoteText, setQuoteText] = useState('')
  const [quoteAuthor, setQuoteAuthor] = useState('')
  const quoteTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => {
    setQuoteText(defaultQuote?.text ?? '')
    setQuoteAuthor(defaultQuote?.author ?? '')
  }, [defaultQuote?.text, defaultQuote?.author])

  const saveQuote = (text: string, author: string) => {
    if (quoteTimer.current) clearTimeout(quoteTimer.current)
    quoteTimer.current = setTimeout(() => saveDefaultQuote(text, author), 600)
  }
  const { data: allTags = [] } = useQuery({ queryKey: ['tags'], queryFn: fetchAllTags })

  const sorted = [...(weeks ?? [])].sort((a, b) => b.start_date.localeCompare(a.start_date))

  const [newDate, setNewDate] = useState(nextMonday)
  const [creating, setCreating] = useState(false)
  const [createError, setCreateError] = useState<string | null>(null)

  const saveTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  const handleCreate = async () => {
    setCreating(true)
    setCreateError(null)
    try {
      await createWeek(newDate)
      await qc.invalidateQueries({ queryKey: ['weeks'] })
      setNewDate(nextMonday())
    } catch (e: unknown) {
      setCreateError(e instanceof Error ? e.message : 'Failed')
    } finally {
      setCreating(false)
    }
  }

  const handleTagChange = useCallback((dow: number, tags: string[]) => {
    const updated = { ...(defaultTags ?? {}), [String(dow)]: tags }
    if (saveTimer.current) clearTimeout(saveTimer.current)
    saveTimer.current = setTimeout(() => saveDefaultDayTags(updated), 500)
    qc.setQueryData(['default-day-tags'], updated)
  }, [defaultTags, qc])

  return (
    <WeekLayout>
      <div className="flex-1 overflow-y-auto p-8 max-w-2xl mx-auto w-full">

        {/* ── Weeks ─────────────────────────────────────────────────── */}
        <section className="mb-10">
          <h2 className="font-libertinus-sans text-lg font-semibold mb-4">Weeks</h2>
          <div className="flex items-center gap-3 mb-4">
            <input
              type="date"
              value={newDate}
              onChange={e => setNewDate(e.target.value)}
              className="border border-base-300 rounded-lg px-2 py-1 text-sm bg-base-100"
            />
            <button
              onClick={handleCreate}
              disabled={creating}
              className="px-3 py-1.5 rounded-lg bg-base-content text-base-100 text-sm font-libertinus-sans font-medium disabled:opacity-50"
            >
              {creating ? 'Creating…' : 'Create Week'}
            </button>
            {createError && <span className="text-error text-sm">{createError}</span>}
          </div>
          <div className="flex flex-col gap-1">
            {sorted.map(w => (
              <div key={w.start_date} className={`flex items-center justify-between px-3 py-2 rounded-lg border ${w.start_date === startDate ? 'border-base-content/40 bg-base-200' : 'border-base-300 bg-base-100'}`}>
                <span className="text-sm font-libertinus-sans">{w.start_date} – {w.end_date}</span>
                <Link to={`/week/${w.start_date}/planner`} className="text-sm text-base-content/50 hover:text-base-content">
                  Open →
                </Link>
              </div>
            ))}
          </div>
        </section>

        {/* ── Default Quote ─────────────────────────────────────────── */}
        <section className="mb-10">
          <h2 className="font-libertinus-sans text-lg font-semibold mb-4">Default Quote</h2>
          <div className="flex flex-col gap-2">
            <textarea
              value={quoteText}
              onChange={e => { setQuoteText(e.target.value); saveQuote(e.target.value, quoteAuthor) }}
              placeholder="Quote text…"
              rows={3}
              className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus bg-base-100 resize-none outline-none focus:border-base-content/40"
            />
            <input
              value={quoteAuthor}
              onChange={e => { setQuoteAuthor(e.target.value); saveQuote(quoteText, e.target.value) }}
              placeholder="Author…"
              className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus-sans bg-base-100 outline-none focus:border-base-content/40"
            />
          </div>
        </section>

        {/* ── Default Day Tags ──────────────────────────────────────── */}
        <section>
          <h2 className="font-libertinus-sans text-lg font-semibold mb-4">Default Day Tags</h2>
          {tagsLoading ? (
            <div className="text-sm text-base-content/40">Loading…</div>
          ) : (
            <div className="flex flex-col gap-4">
              {DAY_NAMES.map((name, i) => {
                const dow = i + 1
                const values = defaultTags?.[String(dow)] ?? []
                return (
                  <div key={dow} className="flex items-start gap-4">
                    <span className="text-sm font-libertinus-sans w-20 pt-1 text-base-content/60">{name}</span>
                    <TagPicker label="" values={values} options={allTags} onChange={tags => handleTagChange(dow, tags)} />
                  </div>
                )
              })}
            </div>
          )}
        </section>

      </div>
    </WeekLayout>
  )
}
