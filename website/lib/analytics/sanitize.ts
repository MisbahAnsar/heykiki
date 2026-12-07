// Turns untrusted browser input into rows we are willing to store. Whitelist-only: anything unknown is dropped, text is
// truncated, and nothing that could carry personal content (query strings, form values, page text, e-mails) is kept.
import { EVENT_TYPES, type Device, type EventRow, type EventType, type RawEvent } from './types.ts'

export const MAX_EVENTS_PER_BATCH = 20
export const MAX_BODY_BYTES = 12_000

export const SID_RE = /^[a-z0-9]{16,40}$/
const CLICK_NAME_RE = /^[a-z0-9_-]{1,24}:[a-z0-9_.-]{1,40}$/
const SECTION_RE = /^[a-z0-9_-]{1,40}$/
const HOST_RE = /^[a-z0-9.-]{1,100}$/
const SCROLL_STEPS = new Set([25, 50, 75, 100])
const ERROR_NAMES = new Set(['error', 'unhandledrejection'])

const CONTROL = new RegExp('[\\x00-\\x1f\\x7f-\\x9f' + String.fromCharCode(0x2028, 0x2029) + ']', 'g')   // control chars and line/paragraph separators

const str = (v: unknown): string | null => (typeof v === 'string' ? v : null)

/** Trim, drop control characters, collapse spaces, cut to `max` characters. Empty → null. */
export function clean(v: unknown, max: number): string | null {
  const s = str(v)
  if (s === null) return null
  const out = s.replace(CONTROL, ' ').replace(/\s+/g, ' ').trim().slice(0, max)
  return out === '' ? null : out
}

/** "/pricing?x=1#a" → "/pricing". Only same-site paths; anything else → null. Query and hash are never stored. */
export function cleanPath(v: unknown): string | null {
  const s = str(v)
  if (s === null || !s.startsWith('/') || s.startsWith('//')) return null
  const p = s.split(/[?#]/)[0].replace(CONTROL, '').slice(0, 200)
  return p === '' ? '/' : p
}

/** Pages we never track: owner dashboards and the API. */
export function isUntrackedPath(path: string | null): boolean {
  return !!path && (
    path === '/analytics' || path.startsWith('/analytics/') ||
    path === '/admin' || path.startsWith('/admin/') ||
    path.startsWith('/api/')
  )
}

/** "https://www.Google.com/search?q=secret" → "google.com". Host only; our own site and junk → null. */
export function referrerHost(v: unknown, ownHosts: readonly string[]): string | null {
  const s = str(v)
  if (!s || s.length > 2000) return null
  let host: string
  try {
    const u = new URL(s)
    if (u.protocol !== 'http:' && u.protocol !== 'https:') return null
    host = u.hostname.toLowerCase()
  } catch {
    return null
  }
  host = host.replace(/^www\./, '')
  if (!HOST_RE.test(host)) return null
  const own = ownHosts.map((h) => h.toLowerCase().replace(/^www\./, '').split(':')[0])
  if (own.includes(host)) return null
  return host
}

/** One utm_* value: lower-case, short, no control characters. */
export function utm(v: unknown): string | null {
  const s = clean(v, 60)
  return s ? s.toLowerCase() : null
}

/** Read utm_source / utm_medium / utm_campaign out of a query string (used by the browser; pure so it can be tested). */
export function parseUtm(search: string): { utm_source: string | null; utm_medium: string | null; utm_campaign: string | null } {
  const p = new URLSearchParams(search)
  return { utm_source: utm(p.get('utm_source')), utm_medium: utm(p.get('utm_medium')), utm_campaign: utm(p.get('utm_campaign')) }
}

/** Remove things that could identify a person from an error message: e-mails, long tokens, query strings. */
export function scrubMessage(v: unknown): string | null {
  const s = clean(v, 400)
  if (!s) return null
  return s
    .replace(/[\w.+-]+@[\w-]+(\.[\w-]+)+/g, '[email]')
    .replace(/\?[^\s'")]*/g, '')
    .replace(/\b[A-Za-z0-9_-]{32,}\b/g, '[token]')
    .slice(0, 200)
}

export type Context = {
  sid: string
  vid: string | null
  userId: string | null
  ownHosts: readonly string[]
  env: { browser: string; os: string; device: Device; country: string | null }
}

const blank = (): Omit<EventRow, 'sid' | 'vid' | 'user_id' | 'type'> => ({
  name: null, path: null, value: null, detail: null, referrer: null, utm_source: null, utm_medium: null, utm_campaign: null,
  device: null, browser: null, os: null, country: null,
})

/** Validate one event. Returns the row to store, or null to drop it. */
export function sanitizeEvent(raw: unknown, ctx: Context): EventRow | null {
  if (!raw || typeof raw !== 'object') return null
  const e = raw as RawEvent
  const type = str(e.type) as EventType | null
  if (!type || !(EVENT_TYPES as readonly string[]).includes(type)) return null

  const path = cleanPath(e.path)
  if (isUntrackedPath(path)) return null
  const row: EventRow = { sid: ctx.sid, vid: ctx.vid, user_id: ctx.userId, type, ...blank(), path }

  switch (type) {
    case 'pageview': {
      if (!path) return null
      row.referrer = referrerHost(e.referrer, ctx.ownHosts)
      row.utm_source = utm(e.utm_source)
      row.utm_medium = utm(e.utm_medium)
      row.utm_campaign = utm(e.utm_campaign)
      row.device = ctx.env.device
      row.browser = ctx.env.browser
      row.os = ctx.env.os
      row.country = ctx.env.country
      return row
    }
    case 'click': {
      const name = clean(e.name, 65)
      if (!name || !CLICK_NAME_RE.test(name)) return null
      row.name = name
      const host = clean(e.detail, 100)?.toLowerCase() ?? null
      row.detail = host && HOST_RE.test(host) ? host : null   // only the destination host of an outside link
      return row
    }
    case 'section': {
      const name = clean(e.name, 40)
      if (!name || !SECTION_RE.test(name)) return null
      row.name = name
      return row
    }
    case 'scroll': {
      const v = typeof e.value === 'number' ? Math.round(e.value) : NaN
      if (!SCROLL_STEPS.has(v)) return null
      row.value = v
      return row
    }
    case 'leave': {
      const v = typeof e.value === 'number' ? Math.round(e.value) : NaN
      if (!Number.isFinite(v) || v < 1) return null
      row.value = Math.min(v, 1800)   // seconds the page was visible, capped at 30 minutes
      return row
    }
    case 'error': {
      const name = clean(e.name, 30)
      row.name = name && ERROR_NAMES.has(name) ? name : 'error'
      row.detail = scrubMessage(e.detail)
      return row
    }
    case 'signin_start':
    case 'signout':
      return row
    case 'signin_complete':
      return null   // never accepted from the browser as an event: the server adds it itself after checking the session
  }
}

/** Validate a whole batch body. Returns null when it is not usable at all. */
export function sanitizeBatch(body: unknown, ctx: Omit<Context, 'sid'>): { rows: EventRow[]; signinReturn: boolean; sid: string } | null {
  if (!body || typeof body !== 'object') return null
  const b = body as { sid?: unknown; events?: unknown }
  const sid = str(b.sid)
  if (!sid || !SID_RE.test(sid) || !Array.isArray(b.events)) return null
  const rows: EventRow[] = []
  let signinReturn = false
  for (const raw of b.events.slice(0, MAX_EVENTS_PER_BATCH)) {
    if (raw && typeof raw === 'object' && (raw as RawEvent).signin_return === true) signinReturn = true
    const row = sanitizeEvent(raw, { ...ctx, sid })
    if (row) rows.push(row)
  }
  return { rows, signinReturn, sid }
}
