// Parses and validates the date range the dashboard asks for (never trust query strings, even from the owner).
import type { RangeQuery } from './types.ts'

const DAY = 86_400_000
export const MAX_RANGE_DAYS = 400
export const TZ_COOKIE = 'hk-tz'
export type RangePreset = 'today' | '7d' | '30d' | 'custom'

/** YYYY-MM-DD of `date` as a calendar day in `tz`. */
export function ymdInZone(date: Date, tz: string): string {
  const zone = validTimeZone(tz) ? tz : 'UTC'
  return new Intl.DateTimeFormat('en-CA', { timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(date)
}

/** Midnight of YYYY-MM-DD in `tz`, as a UTC Date. */
export function zonedDateTime(ymd: string, tz: string): Date {
  const zone = validTimeZone(tz) ? tz : 'UTC'
  if (!/^\d{4}-\d{2}-\d{2}$/.test(ymd)) return new Date(Number.NaN)
  let utc = Date.parse(`${ymd}T00:00:00.000Z`)
  const fmt = new Intl.DateTimeFormat('en-US', {
    timeZone: zone,
    hourCycle: 'h23',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  })
  for (let i = 0; i < 4; i++) {
    const parts = Object.fromEntries(fmt.formatToParts(new Date(utc)).filter((p) => p.type !== 'literal').map((p) => [p.type, p.value]))
    const asUtc = Date.UTC(+parts.year, +parts.month - 1, +parts.day, +parts.hour, +parts.minute, +parts.second)
    const wanted = Date.UTC(+ymd.slice(0, 4), +ymd.slice(5, 7) - 1, +ymd.slice(8, 10), 0, 0, 0)
    const delta = wanted - asUtc
    if (delta === 0) break
    utc += delta
  }
  return new Date(utc)
}

export function startOfZonedDay(now: Date, tz: string): Date {
  return zonedDateTime(ymdInZone(now, tz), tz)
}

export function addDays(d: Date, n: number): Date {
  return new Date(d.getTime() + n * DAY)
}

/** Dashboard presets. `customFrom` / `customTo` are YYYY-MM-DD in `tz`. */
export function rangeForPreset(preset: RangePreset, tz: string, customFrom = '', customTo = '', now = new Date()): { from: Date; to: Date } | null {
  const zone = validTimeZone(tz) ? tz : 'UTC'
  const start = startOfZonedDay(now, zone)
  if (preset === 'today') return { from: start, to: addDays(start, 1) }
  if (preset === '7d') return { from: addDays(start, -6), to: addDays(start, 1) }
  if (preset === '30d') return { from: addDays(start, -29), to: addDays(start, 1) }
  if (!customFrom || !customTo) return null
  const from = zonedDateTime(customFrom, zone)
  const to = addDays(zonedDateTime(customTo, zone), 1)
  if (!Number.isFinite(from.getTime()) || !Number.isFinite(to.getTime()) || to <= from) return null
  return { from, to }
}

export function validTimeZone(tz: unknown): tz is string {
  if (typeof tz !== 'string' || tz.length === 0 || tz.length > 64 || !/^[A-Za-z0-9_+\-/]+$/.test(tz)) return false
  try {
    new Intl.DateTimeFormat('en', { timeZone: tz })
    return true
  } catch {
    return false
  }
}

export function parseRange(p: URLSearchParams, now = Date.now()): RangeQuery | null {
  const f = p.get('from')
  const t = p.get('to')
  if (!f || !t || f.length > 40 || t.length > 40) return null
  const from = Date.parse(f)
  const to = Date.parse(t)
  if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) return null
  if (to - from > MAX_RANGE_DAYS * DAY) return null
  if (from < Date.UTC(2020, 0, 1) || to > now + 2 * DAY) return null
  const tzRaw = p.get('tz') ?? 'UTC'
  const tz = validTimeZone(tzRaw) ? tzRaw : 'UTC'
  // hourly buckets for up to ~2 days, daily after that
  const bucket: RangeQuery['bucket'] = to - from <= 2 * DAY + 3_600_000 ? 'hour' : 'day'
  return { from: new Date(from).toISOString(), to: new Date(to).toISOString(), tz, bucket }
}

/** Positive integer from a query string within [min, max], else the fallback. */
export function intParam(v: string | null, fallback: number, min: number, max: number): number {
  if (v === null || !/^\d{1,15}$/.test(v)) return fallback
  return Math.min(Math.max(Number(v), min), max)
}

export const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
