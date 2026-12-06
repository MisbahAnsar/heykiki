// Pure helpers for the signed-in account dashboard. Safe to unit-test.

export const FREE_VOICE_MONTHLY = 5_000
export const TRIAL_VOICE_LIMIT = 20_000
export const PRO_MACS = 2

export type Plan = 'free' | 'pro'

export type RawAccountEvent = {
  id?: number
  type: string
  name: string | null
  path: string | null
  created_at: string
  country: string | null
  device: string | null
  sid: string | null
}

export type SiteStats = {
  pageviews: number
  sessions: number
  lastVisit: string | null
  daysActive: number
  countries: { label: string; count: number }[]
  devices: { label: string; count: number }[]
  pages: { path: string; views: number }[]
  recent: RawAccountEvent[]
  series: { day: string; views: number }[]
}

export function utcMonthLabel(now = new Date()): string {
  return now.toLocaleString('en-GB', { month: 'long', year: 'numeric', timeZone: 'UTC' })
}

export function daysLeftInUtcMonth(now = new Date()): number {
  const y = now.getUTCFullYear()
  const m = now.getUTCMonth()
  const next = Date.UTC(y, m + 1, 1)
  return Math.max(1, Math.ceil((next - now.getTime()) / 86_400_000))
}

export function voiceCap(plan: Plan): number | null {
  return plan === 'pro' ? null : FREE_VOICE_MONTHLY
}

function dayKey(iso: string): string {
  return iso.slice(0, 10)
}

function emptySeries(days: number, now = new Date()): { day: string; views: number }[] {
  const out: { day: string; views: number }[] = []
  for (let i = days - 1; i >= 0; i--) {
    const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() - i))
    out.push({ day: d.toISOString().slice(0, 10), views: 0 })
  }
  return out
}

export function summariseSite(rows: RawAccountEvent[], now = new Date(), windowDays = 30): SiteStats {
  const since = now.getTime() - windowDays * 86_400_000
  const inWindow = rows.filter((r) => Date.parse(r.created_at) >= since)
  const pageviews = inWindow.filter((r) => r.type === 'pageview')
  const sessions = new Set(pageviews.map((r) => r.sid).filter(Boolean))
  const days = new Set(pageviews.map((r) => dayKey(r.created_at)))
  const last = rows[0]?.created_at ?? null

  const countBy = (key: (r: RawAccountEvent) => string) => {
    const m = new Map<string, number>()
    for (const r of pageviews) {
      const k = key(r)
      m.set(k, (m.get(k) ?? 0) + 1)
    }
    return [...m.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).map(([label, count]) => ({ label, count }))
  }

  const pagesMap = new Map<string, number>()
  for (const r of pageviews) {
    const p = r.path || '/'
    pagesMap.set(p, (pagesMap.get(p) ?? 0) + 1)
  }
  const pages = [...pagesMap.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, 8).map(([path, views]) => ({ path, views }))

  const series = emptySeries(windowDays, now)
  const idx = new Map(series.map((s, i) => [s.day, i]))
  for (const r of pageviews) {
    const i = idx.get(dayKey(r.created_at))
    if (i !== undefined) series[i].views += 1
  }

  const recent = rows.filter((r) => r.type !== 'scroll' && r.type !== 'leave').slice(0, 12)

  return {
    pageviews: pageviews.length,
    sessions: sessions.size,
    lastVisit: last,
    daysActive: days.size,
    countries: countBy((r) => r.country || 'unknown').slice(0, 6),
    devices: countBy((r) => r.device || 'unknown').slice(0, 4),
    pages,
    recent,
    series,
  }
}

export const ACCOUNT_FEATURES: { id: string; label: string; hint: string; free: boolean; voice?: boolean }[] = [
  { id: 'island', label: 'the island & closed notch', hint: 'music, timers, battery, downloads, clipboard', free: true },
  { id: 'talk', label: 'talk with ⌃space or “hey kiki”', hint: 'speech stays on your mac', free: true },
  { id: 'voice', label: 'kiki’s natural voice', hint: '5,000 characters a month on free; no cap on pro', free: true, voice: true },
  { id: 'ask', label: 'ask, explain, summarise a folder', hint: 'answers on the island', free: true },
  { id: 'claude', label: 'claude code alerts & approvals', hint: 'stays on your mac', free: true },
  { id: 'apps', label: 'open apps, type, send & shortcuts', hint: 'kiki asks first', free: false },
  { id: 'rewrite', label: 'rewrite, translate & draft replies', hint: 'from anything on screen', free: false },
  { id: 'rules', label: 'rules that keep working', hint: 'say it once', free: false },
  { id: 'brief', label: 'morning brief, recap & spoken alerts', hint: 'kiki talks you through the day', free: false },
  { id: 'remind', label: 'reminders, notes & clipboard memory', hint: 'plus deep work and wind down', free: false },
]
