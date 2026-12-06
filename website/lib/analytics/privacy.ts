// Privacy rules for the collector. Pure functions so they can be tested.
import { createHash } from 'node:crypto'

type HeaderReader = { get(name: string): string | null }

/** Do Not Track (DNT: 1) or Global Privacy Control (Sec-GPC: 1) → we do not record anything. */
export function optedOut(h: HeaderReader): boolean {
  return h.get('dnt') === '1' || h.get('sec-gpc') === '1'
}

/** Is the request's Origin (if any) our own site? Requests without an Origin header (same-origin sendBeacon in some browsers) pass. */
export function sameOrigin(h: HeaderReader): boolean {
  const origin = h.get('origin')
  if (!origin) return true
  const host = (h.get('x-forwarded-host') ?? h.get('host') ?? '').split(',')[0].trim().toLowerCase()
  try {
    return new URL(origin).host.toLowerCase() === host
  } catch {
    return false
  }
}

/** The UTC calendar day, e.g. "2026-12-06". The visitor hash rotates when this changes. */
export function dayKey(now: Date): string {
  return now.toISOString().slice(0, 10)
}

/**
 * Anonymous per-day visitor id: sha256(daily salt + IP + user-agent), cut to 16 hex chars. The IP and user-agent are never
 * stored. The salt is random, kept in the database for ~2 days and then deleted, so yesterday's ids can no longer be
 * recomputed or linked to a person or to today's id.
 */
export function visitorHash(salt: string, ip: string, ua: string): string {
  return createHash('sha256').update(`${salt}|${ip}|${ua}`).digest('hex').slice(0, 16)
}

/** First address of x-forwarded-for (the visitor, as the host reports it). Used only to build the hash above. */
export function requestIp(h: HeaderReader): string {
  return h.get('x-forwarded-for')?.split(',')[0]?.trim() || h.get('x-real-ip') || 'unknown'
}

/** Two-letter country from the hosting provider's free geo header (Vercel / Cloudflare), or null. */
export function countryFrom(h: HeaderReader): string | null {
  const c = (h.get('x-vercel-ip-country') ?? h.get('cf-ipcountry') ?? '').trim().toUpperCase()
  return /^[A-Z]{2}$/.test(c) && c !== 'XX' && c !== 'T1' ? c : null
}
