// Pure aggregation over event rows. This is what the DEV in-memory store uses; it mirrors the SQL functions in
// supabase/migrations/0002_analytics.sql one-to-one (the production dashboard runs the SQL). Keep them in step.
import type {
  ActivityRow, CampaignRow, ClickRow, CountRow, ErrorRow, EventRow, FunnelStep, Overview, PageRow, RangeQuery, SeriesPoint, Totals, UserRow,
} from './types.ts'

export type Profile = { email: string | null; name: string | null; plan: string | null }
export type StoredEvent = EventRow & { id: number; created_at: string }

const ms = (iso: string) => Date.parse(iso)
const inRange = (e: StoredEvent, from: number, to: number) => ms(e.created_at) >= from && ms(e.created_at) < to

function distinct<T>(xs: Iterable<T | null | undefined>): number {
  const s = new Set<T>()
  for (const x of xs) if (x !== null && x !== undefined) s.add(x)
  return s.size
}

/** Local wall-clock bucket start ("2026-12-06T14:00" or "2026-12-06T00:00") of an instant in an IANA time zone. */
export function bucketKey(at: number | Date, tz: string, bucket: 'hour' | 'day'): string {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23',
  }).formatToParts(at)
  const g = (t: string) => parts.find((p) => p.type === t)?.value ?? '00'
  return `${g('year')}-${g('month')}-${g('day')}T${bucket === 'hour' ? g('hour') : '00'}:00`
}

/** All bucket labels from `from` to `to` (end exclusive), like generate_series over local wall-clock time. */
export function bucketLabels(from: number, to: number, tz: string, bucket: 'hour' | 'day'): string[] {
  const start = bucketKey(from, tz, bucket)
  const end = bucketKey(to - 1, tz, bucket)
  const step = bucket === 'hour' ? 3_600_000 : 86_400_000
  const out: string[] = []
  // walk the wall-clock labels as if they were UTC so DST never skips or repeats one
  for (let t = Date.parse(start + ':00Z'); t <= Date.parse(end + ':00Z'); t += step) out.push(new Date(t).toISOString().slice(0, 16))
  return out
}

const byCountThenLabel = (a: CountRow, b: CountRow) => b.count - a.count || (a.label < b.label ? -1 : a.label > b.label ? 1 : 0)
const cmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0)

function group<T>(items: T[], key: (t: T) => string): Map<string, T[]> {
  const m = new Map<string, T[]>()
  for (const i of items) {
    const k = key(i)
    const l = m.get(k)
    if (l) l.push(i)
    else m.set(k, [i])
  }
  return m
}

function countRows(items: StoredEvent[], label: (e: StoredEvent) => string, limit: number): CountRow[] {
  return [...group(items, label)].map(([l, v]) => ({ label: l, count: v.length })).sort(byCountThenLabel).slice(0, limit)
}

const avg = (xs: number[]): number | null => (xs.length ? Math.round(xs.reduce((a, b) => a + b, 0) / xs.length) : null)

export function overview(all: StoredEvent[], q: RangeQuery): Overview {
  const from = ms(q.from)
  const to = ms(q.to)
  const ev = all.filter((e) => inRange(e, from, to))
  const pv = ev.filter((e) => e.type === 'pageview')
  const firstPv: StoredEvent[] = []
  {
    const sorted = [...pv].sort((a, b) => cmp(a.sid, b.sid) || ms(a.created_at) - ms(b.created_at) || a.id - b.id)
    let last = ''
    for (const e of sorted) if (e.sid !== last) { firstPv.push(e); last = e.sid }
  }
  const isDownload = (e: StoredEvent) => e.type === 'click' && !!e.name?.startsWith('download:')
  const isCheckout = (e: StoredEvent) => e.type === 'click' && !!e.name?.startsWith('checkout:')
  const downloads = ev.filter(isDownload)
  const checkouts = ev.filter(isCheckout)
  const signins = ev.filter((e) => e.type === 'signin_complete')

  const totals: Totals = {
    visitors: distinct(pv.map((e) => e.vid)),
    sessions: distinct(pv.map((e) => e.sid)),
    pageviews: pv.length,
    signed_in_users: distinct(ev.map((e) => e.user_id)),
    downloads: downloads.length,
    download_sessions: distinct(downloads.map((e) => e.sid)),
    checkouts: checkouts.length,
    checkout_sessions: distinct(checkouts.map((e) => e.sid)),
    signins: signins.length,
    signin_sessions: distinct(signins.map((e) => e.sid)),
    errors: ev.filter((e) => e.type === 'error').length,
    avg_seconds: avg(ev.filter((e) => e.type === 'leave').map((e) => e.value ?? 0)),
  }

  const labels = bucketLabels(from, to, q.tz, q.bucket)
  const buckets = new Map<string, StoredEvent[]>(labels.map((l) => [l, []]))
  for (const e of ev) buckets.get(bucketKey(ms(e.created_at), q.tz, q.bucket))?.push(e)
  const series: SeriesPoint[] = labels.map((t) => {
    const b = buckets.get(t) ?? []
    const bp = b.filter((e) => e.type === 'pageview')
    return {
      t,
      pageviews: bp.length,
      visitors: distinct(bp.map((e) => e.vid)),
      sessions: distinct(bp.map((e) => e.sid)),
      downloads: b.filter(isDownload).length,
      checkouts: b.filter(isCheckout).length,
      signins: b.filter((e) => e.type === 'signin_complete').length,
    }
  })

  const pages: PageRow[] = [...group(ev.filter((e) => (e.type === 'pageview' || e.type === 'leave') && e.path), (e) => e.path as string)]
    .map(([path, items]) => {
      const views = items.filter((e) => e.type === 'pageview')
      return { path, views: views.length, sessions: distinct(views.map((e) => e.sid)), avg_seconds: avg(items.filter((e) => e.type === 'leave').map((e) => e.value ?? 0)) }
    })
    .filter((p) => p.views > 0)
    .sort((a, b) => b.views - a.views || cmp(a.path, b.path))
    .slice(0, 15)

  const sources = countRows(firstPv, (e) => e.utm_source ?? e.referrer ?? '(direct)', 10)
  const campaigns: CampaignRow[] = [
    ...group(firstPv.filter((e) => e.utm_source || e.utm_medium || e.utm_campaign), (e) => JSON.stringify([e.utm_source ?? '', e.utm_medium ?? '', e.utm_campaign ?? ''])),
  ]
    .map(([k, v]) => { const [source, medium, campaign] = JSON.parse(k) as string[]; return { source, medium, campaign, sessions: v.length } })
    .sort((a, b) => b.sessions - a.sessions || cmp(a.source, b.source) || cmp(a.medium, b.medium) || cmp(a.campaign, b.campaign))
    .slice(0, 10)

  const clicks: ClickRow[] = [
    ...group(ev.filter((e) => e.type === 'click' || e.type === 'signin_start' || e.type === 'signin_complete' || e.type === 'signout'), (e) => (e.type === 'click' ? (e.name ?? '') : e.type)),
  ]
    .map(([name, v]) => ({ name, clicks: v.length, sessions: distinct(v.map((e) => e.sid)) }))
    .sort((a, b) => b.clicks - a.clicks || cmp(a.name, b.name))
    .slice(0, 80)

  const scroll: CountRow[] = [...group(ev.filter((e) => e.type === 'scroll'), (e) => String(e.value))]
    .map(([label, v]) => ({ label, count: v.length }))
    .sort((a, b) => Number(a.label) - Number(b.label))

  const errors: ErrorRow[] = [
    ...group(ev.filter((e) => e.type === 'error'), (e) => JSON.stringify([e.name ?? 'error', e.detail ?? '', e.path ?? ''])),
  ]
    .map(([k, v]) => {
      const [name, detail, path] = JSON.parse(k) as string[]
      return { name, detail, path, count: v.length, last_seen: v.map((e) => e.created_at).sort().at(-1) as string }
    })
    .sort((a, b) => b.count - a.count || cmp(b.last_seen, a.last_seen))
    .slice(0, 10)

  const funnel: FunnelStep[] = [
    { key: 'visit', label: 'visited the site', sessions: totals.sessions },
    { key: 'pricing', label: 'saw the pricing section', sessions: distinct(ev.filter((e) => e.type === 'section' && e.name === 'pricing').map((e) => e.sid)) },
    { key: 'download', label: 'clicked download', sessions: totals.download_sessions },
    { key: 'checkout', label: 'clicked get pro', sessions: totals.checkout_sessions },
    { key: 'signin', label: 'signed in', sessions: totals.signin_sessions },
  ]

  return {
    totals, series, pages, sources, campaigns,
    countries: countRows(firstPv, (e) => e.country ?? 'unknown', 12),
    devices: countRows(firstPv, (e) => e.device ?? 'unknown', 5),
    browsers: countRows(firstPv, (e) => e.browser ?? 'unknown', 8),
    systems: countRows(firstPv, (e) => e.os ?? 'unknown', 8),
    clicks, scroll, errors, funnel,
  }
}

const NOISE = new Set(['scroll', 'leave'])

function toActivity(e: StoredEvent, profile: (id: string) => Profile | undefined): ActivityRow {
  return {
    id: e.id, created_at: e.created_at, type: e.type, name: e.name, path: e.path, value: e.value, detail: e.detail, sid: e.sid,
    user_id: e.user_id, email: e.user_id ? (profile(e.user_id)?.email ?? null) : null, country: e.country, device: e.device,
  }
}

/** Newest first; returns up to `limit + 1` rows so the caller can tell whether there is more (like the SQL function). */
export function activity(all: StoredEvent[], q: { from: string; to: string }, before: number | null, limit: number, profile: (id: string) => Profile | undefined): ActivityRow[] {
  const from = ms(q.from)
  const to = ms(q.to)
  const n = Math.min(Math.max(limit, 1), 100) + 1
  return all
    .filter((e) => inRange(e, from, to) && !NOISE.has(e.type) && (before === null || e.id < before))
    .sort((a, b) => b.id - a.id)
    .slice(0, n)
    .map((e) => toActivity(e, profile))
}

function userRow(userId: string, all: StoredEvent[], profile: (id: string) => Profile | undefined): UserRow | null {
  const own = all.filter((e) => e.user_id === userId)
  if (own.length === 0) return null
  const times = own.map((e) => e.created_at).sort()
  const p = profile(userId)
  return {
    user_id: userId, email: p?.email ?? null, name: p?.name ?? null, plan: p?.plan ?? null,
    first_seen: times[0], last_seen: times[times.length - 1], events: own.length, sessions: distinct(own.map((e) => e.sid)),
  }
}

export function users(all: StoredEvent[], search: string, offset: number, limit: number, profile: (id: string) => Profile | undefined): { total: number; rows: UserRow[] } {
  const ids = [...new Set(all.filter((e) => e.user_id).map((e) => e.user_id as string))]
  const q = search.trim().toLowerCase()
  const rows = ids
    .map((id) => userRow(id, all, profile) as UserRow)
    .filter((u) => !q || (u.email ?? '').toLowerCase().includes(q) || (u.name ?? '').toLowerCase().includes(q) || u.user_id === q)
    .sort((a, b) => cmp(b.last_seen, a.last_seen) || cmp(a.user_id, b.user_id))
  return { total: rows.length, rows: rows.slice(Math.max(offset, 0), Math.max(offset, 0) + Math.min(Math.max(limit, 1), 100)) }
}

export function timeline(all: StoredEvent[], userId: string, before: number | null, limit: number, profile: (id: string) => Profile | undefined) {
  const sids = new Set(all.filter((e) => e.user_id === userId).map((e) => e.sid))
  const n = Math.min(Math.max(limit, 1), 200) + 1
  const rows = all
    .filter((e) => (e.user_id === userId || (e.user_id === null && sids.has(e.sid))) && !NOISE.has(e.type) && (before === null || e.id < before))
    .sort((a, b) => b.id - a.id)
    .slice(0, n)
    .map((e) => ({ ...toActivity(e, profile), signed_in: e.user_id !== null }))
  return { user: before === null ? userRow(userId, all, profile) : null, rows }
}
