// Parses and validates the date range the dashboard asks for (never trust query strings, even from the owner).
import type { RangeQuery } from './types.ts'

const DAY = 86_400_000
export const MAX_RANGE_DAYS = 400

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
