import { after, NextResponse } from 'next/server'
import { getAuthUser, ownerEmails } from '@/lib/analytics/auth'
import { isOwner } from '@/lib/analytics/allowlist'
import { clientIp, rateLimited } from '@/lib/ratelimit'
import { countryFrom, dayKey, optedOut, requestIp, sameOrigin, visitorHash } from '@/lib/analytics/privacy'
import { MAX_BODY_BYTES, sanitizeBatch } from '@/lib/analytics/sanitize'
import { parseUa, isBot } from '@/lib/analytics/ua'
import { getStore } from '@/lib/analytics/store'
import type { EventRow } from '@/lib/analytics/types'

// First-party collector for website analytics. It answers 204 to everything (so a caller learns nothing), writes only after
// every privacy check passed, and never stores the IP address or the user-agent.
export const dynamic = 'force-dynamic'
const done = () => new NextResponse(null, { status: 204, headers: { 'cache-control': 'no-store' } })

let lastPurge = 0   // per server instance: clean up old rows about every 6 hours
const PURGE_EVERY_MS = 6 * 3_600_000
const RETENTION_DAYS = 180

export async function POST(req: Request) {
  try {
    const h = req.headers
    if (optedOut(h)) return done()                    // Do Not Track / Global Privacy Control
    const ua = h.get('user-agent')
    if (isBot(ua)) return done()
    if (!sameOrigin(h)) return done()
    const len = Number(h.get('content-length') ?? '0')
    if (len > MAX_BODY_BYTES) return done()
    if (rateLimited('collect', clientIp(req), 90)) return new NextResponse(null, { status: 429 })

    const store = await getStore()
    if (!store) return done()                         // analytics not set up on this server

    const text = await req.text()
    if (text.length > MAX_BODY_BYTES) return done()
    let body: unknown
    try { body = JSON.parse(text) } catch { return done() }

    // who is this? (only looked up when a sign-in cookie exists). The owner's own visits are never recorded.
    const user = await getAuthUser()
    if (user && isOwner(user, ownerEmails())) return done()

    const host = (h.get('x-forwarded-host') ?? h.get('host') ?? '').split(',')[0].trim().toLowerCase()
    const now = new Date()
    const salt = await store.salt(dayKey(now))
    const vid = visitorHash(salt, requestIp(h), ua ?? '')
    const { browser, os, device } = parseUa(ua)
    const batch = sanitizeBatch(body, {
      vid, userId: user?.id ?? null, ownHosts: [host, 'heykiki.lol', 'www.heykiki.lol'],
      env: { browser, os, device, country: countryFrom(h) },
    })
    if (!batch || batch.rows.length === 0) return done()

    const rows: EventRow[] = [...batch.rows]
    // The browser says "I just came back from the Google sign-in"; we only believe it when the session cookie is really signed in.
    if (batch.signinReturn && user) {
      rows.unshift({ ...rows[0], type: 'signin_complete', name: null, value: null, detail: null, referrer: null, utm_source: null, utm_medium: null,
        utm_campaign: null, device: null, browser: null, os: null, country: null, path: '/account' })
    }
    await store.insert(rows)

    if (Date.now() - lastPurge > PURGE_EVERY_MS) {
      lastPurge = Date.now()
      after(() => store.purge(RETENTION_DAYS).catch(() => {}))
    }
  } catch (err) {
    console.error('analytics collect failed:', err instanceof Error ? err.message : 'unknown error')   // never the payload
  }
  return done()
}

// Everything else: nothing here.
export const GET = () => new NextResponse(null, { status: 404 })
