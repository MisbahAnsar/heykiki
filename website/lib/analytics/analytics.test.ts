// Run with: npm test   (node's built-in test runner; no extra dependency)
import test from 'node:test'
import assert from 'node:assert/strict'
import { isBot, parseUa } from './ua.ts'
import { optedOut, sameOrigin, dayKey, visitorHash, countryFrom, requestIp } from './privacy.ts'
import { parseAllowlist, isOwner, ownerAllowlist, OWNER_EMAIL } from './allowlist.ts'
import { cleanPath, isUntrackedPath, referrerHost, parseUtm, scrubMessage, sanitizeEvent, sanitizeBatch, MAX_EVENTS_PER_BATCH, type Context } from './sanitize.ts'
import { touchSession, readSession, idFromBytes, SESSION_IDLE_MS, type SessionState } from './session.ts'
import { parseRange, intParam, startOfZonedDay, rangeForPreset, ymdInZone } from './range.ts'
import { bucketKey, bucketLabels, overview, timeline, users, activity, type StoredEvent } from './aggregate.ts'

const hdr = (o: Record<string, string>) => ({ get: (k: string) => o[k.toLowerCase()] ?? null })
const CHROME_MAC = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
const SAFARI_IPHONE = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1'

test('bots are ignored, people are not', () => {
  for (const ua of [null, '', 'curl/8.1', 'Googlebot/2.1 (+http://www.google.com/bot.html)', 'Mozilla/5.0 (compatible; bingbot/2.0)',
    'Mozilla/5.0 AppleWebKit/537.36 HeadlessChrome/120.0 Safari/537.36', 'Mozilla/5.0 (X11; Linux x86_64) Lighthouse', 'python-requests/2.31 something long enough here',
    'Mozilla/5.0 (compatible; GPTBot/1.0)', 'Mozilla/5.0 (compatible; Bytespider; +http://www.bytedance.com)', 'Mozilla/5.0 AppleWebKit/537.36 (compatible; PerplexityBot/1.0)', 'Slackbot-LinkExpanding 1.0 (+https://api.slack.com/robots)']) assert.equal(isBot(ua), true, String(ua))
  for (const ua of [CHROME_MAC, SAFARI_IPHONE,
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 DuckDuckGo/7 Safari/605.1.15',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Cursor/2.0 Chrome/128.0.0.0 Safari/537.36']) assert.equal(isBot(ua), false, ua)
})

test('user agent → coarse browser / os / device', () => {
  assert.deepEqual(parseUa(CHROME_MAC), { browser: 'Chrome', os: 'macOS', device: 'desktop' })
  assert.deepEqual(parseUa(SAFARI_IPHONE), { browser: 'Safari', os: 'iOS', device: 'mobile' })
  assert.deepEqual(parseUa('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36 Edg/126.0'), { browser: 'Edge', os: 'Windows', device: 'desktop' })
  assert.equal(parseUa('Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/126 Mobile Safari/537.36').device, 'mobile')
  assert.equal(parseUa('Mozilla/5.0 (Linux; Android 13; SM-X700) AppleWebKit/537.36 Chrome/126 Safari/537.36').device, 'tablet')
  assert.equal(parseUa('Mozilla/5.0 (iPad; CPU OS 17_5 like Mac OS X) AppleWebKit/605.1.15 Version/17.5 Mobile/15E148 Safari/604.1').device, 'tablet')
  assert.equal(parseUa(null).browser, 'Other')
})

test('Do Not Track and Global Privacy Control are honoured', () => {
  assert.equal(optedOut(hdr({ dnt: '1' })), true)
  assert.equal(optedOut(hdr({ 'sec-gpc': '1' })), true)
  assert.equal(optedOut(hdr({ dnt: '0' })), false)
  assert.equal(optedOut(hdr({})), false)
})

test('origin check', () => {
  assert.equal(sameOrigin(hdr({})), true)
  assert.equal(sameOrigin(hdr({ origin: 'https://heykiki.lol', host: 'heykiki.lol' })), true)
  assert.equal(sameOrigin(hdr({ origin: 'https://evil.example', host: 'heykiki.lol' })), false)
  assert.equal(sameOrigin(hdr({ origin: 'null', host: 'heykiki.lol' })), false)
  assert.equal(sameOrigin(hdr({ origin: 'https://www.heykiki.lol', 'x-forwarded-host': 'www.heykiki.lol', host: 'internal' })), true)
})

test('visitor hash rotates with the salt and never contains the inputs', () => {
  const a = visitorHash('salt-day-1', '203.0.113.9', CHROME_MAC)
  assert.match(a, /^[0-9a-f]{16}$/)
  assert.equal(a, visitorHash('salt-day-1', '203.0.113.9', CHROME_MAC))
  assert.notEqual(a, visitorHash('salt-day-2', '203.0.113.9', CHROME_MAC))
  assert.notEqual(a, visitorHash('salt-day-1', '203.0.113.10', CHROME_MAC))
  assert.ok(!a.includes('203'))
  assert.equal(dayKey(new Date('2026-12-06T23:59:59Z')), '2026-12-06')
  assert.equal(requestIp(hdr({ 'x-forwarded-for': '203.0.113.9, 10.0.0.1' })), '203.0.113.9')
  assert.equal(countryFrom(hdr({ 'x-vercel-ip-country': 'in' })), 'IN')
  assert.equal(countryFrom(hdr({ 'x-vercel-ip-country': 'XX' })), null)
  assert.equal(countryFrom(hdr({})), null)
})

test('owner allowlist parsing and check', () => {
  assert.deepEqual(parseAllowlist(' Me@Example.com, you@x.io ;me@example.com\nbad, @x.io '), ['me@example.com', 'you@x.io'])
  assert.deepEqual(parseAllowlist(undefined), [])
  assert.deepEqual(parseAllowlist(''), [])
  const allow = parseAllowlist('owner@example.com')
  assert.equal(isOwner({ email: 'Owner@Example.com', email_confirmed_at: '2026-01-01' }, allow), true)
  assert.equal(isOwner({ email: 'owner@example.com' }, allow), false)                       // not confirmed
  assert.equal(isOwner({ email: 'other@example.com', email_confirmed_at: 'x' }, allow), false)
  assert.equal(isOwner({ email: 'owner@example.com.evil.io', email_confirmed_at: 'x' }, allow), false)
  assert.equal(isOwner({ email: 'xowner@example.com', email_confirmed_at: 'x' }, allow), false)
  assert.equal(isOwner(null, allow), false)
  assert.equal(isOwner({ email: 'owner@example.com', email_confirmed_at: 'x' }, []), false) // empty allowlist → nobody
  const owners = ownerAllowlist()
  assert.deepEqual(owners, [OWNER_EMAIL])
  assert.equal(isOwner({ email: 'MisbaAnsari444@gmail.com', email_confirmed_at: 'x' }, owners), true)
  assert.equal(isOwner({ email: 'other@gmail.com', email_confirmed_at: 'x' }, owners), false)
})

test('paths: no query strings, no off-site, dashboard excluded', () => {
  assert.equal(cleanPath('/pricing?token=abc#x'), '/pricing')
  assert.equal(cleanPath('/'), '/')
  assert.equal(cleanPath('//evil.com'), null)
  assert.equal(cleanPath('https://x.com'), null)
  assert.equal(cleanPath(42), null)
  assert.equal(isUntrackedPath('/analytics'), true)
  assert.equal(isUntrackedPath('/analytics/foo'), true)
  assert.equal(isUntrackedPath('/analyticsfoo'), false)
  assert.equal(isUntrackedPath('/admin/discounts'), true)
  assert.equal(isUntrackedPath('/admin'), true)
  assert.equal(isUntrackedPath('/administration'), false)
  assert.equal(isUntrackedPath('/api/collect'), true)
  assert.equal(isUntrackedPath('/account'), false)
})

test('referrer host only; own site ignored; junk ignored', () => {
  const own = ['heykiki.lol', 'www.heykiki.lol']
  assert.equal(referrerHost('https://www.Google.com/search?q=my+secret', own), 'google.com')
  assert.equal(referrerHost('https://news.ycombinator.com/item?id=1', own), 'news.ycombinator.com')
  assert.equal(referrerHost('https://heykiki.lol/pricing', own), null)
  assert.equal(referrerHost('https://www.heykiki.lol/', own), null)
  assert.equal(referrerHost('javascript:alert(1)', own), null)
  assert.equal(referrerHost('android-app://com.google.android.gm', own), null)
  assert.equal(referrerHost('', own), null)
})

test('UTM parsing', () => {
  assert.deepEqual(parseUtm('?utm_source=Twitter&utm_medium=Social&utm_campaign=Launch+Week&x=1'), { utm_source: 'twitter', utm_medium: 'social', utm_campaign: 'launch week' })
  assert.deepEqual(parseUtm(''), { utm_source: null, utm_medium: null, utm_campaign: null })
  assert.equal(parseUtm('?utm_source=' + 'a'.repeat(200)).utm_source?.length, 60)
  assert.equal(parseUtm('?utm_source=%00%01x').utm_source, 'x')
})

test('error messages are scrubbed', () => {
  assert.equal(scrubMessage('failed for bob@example.com at /x?token=abc123'), 'failed for [email] at /x')
  assert.equal(scrubMessage('x'.repeat(50)), '[token]')
  assert.equal(scrubMessage('   '), null)
  assert.ok((scrubMessage('word '.repeat(200)) ?? '').length <= 200)
})

const ctx: Context = { sid: 'abcdefghij0123456789', vid: '0123456789abcdef', userId: null, ownHosts: ['heykiki.lol'], env: { browser: 'Chrome', os: 'macOS', device: 'desktop', country: 'IN' } }

test('events: whitelist, shape and limits', () => {
  const pv = sanitizeEvent({ type: 'pageview', path: '/?utm_source=x', referrer: 'https://news.ycombinator.com/item?id=9', utm_source: 'HN', value: 5, name: 'hack' }, ctx)
  assert.ok(pv)
  assert.equal(pv.path, '/'); assert.equal(pv.referrer, 'news.ycombinator.com'); assert.equal(pv.utm_source, 'hn')
  assert.equal(pv.value, null); assert.equal(pv.name, null); assert.equal(pv.country, 'IN'); assert.equal(pv.sid, ctx.sid)
  // env only on page views
  const c = sanitizeEvent({ type: 'click', name: 'download:hero', path: '/' }, ctx)
  assert.ok(c); assert.equal(c.device, null); assert.equal(c.country, null); assert.equal(c.name, 'download:hero')
  assert.equal(sanitizeEvent({ type: 'click', name: 'Download Now!', path: '/' }, ctx), null)      // names are stable ids, not text
  assert.equal(sanitizeEvent({ type: 'click', name: 'a:b c', path: '/' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'click', name: 'external:openai', detail: 'openai.com', path: '/' }, ctx)?.detail, 'openai.com')
  assert.equal(sanitizeEvent({ type: 'click', name: 'external:x', detail: 'https://x.com/?a=b', path: '/' }, ctx)?.detail, null)
  assert.equal(sanitizeEvent({ type: 'scroll', value: 50, path: '/' }, ctx)?.value, 50)
  assert.equal(sanitizeEvent({ type: 'scroll', value: 51, path: '/' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'leave', value: 99999, path: '/' }, ctx)?.value, 1800)
  assert.equal(sanitizeEvent({ type: 'leave', value: 0, path: '/' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'leave', value: '12', path: '/' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'section', name: 'pricing', path: '/' }, ctx)?.name, 'pricing')
  assert.equal(sanitizeEvent({ type: 'section', name: '<script>', path: '/' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'error', name: 'whatever', detail: 'boom for a@b.co', path: '/' }, ctx)?.detail, 'boom for [email]')
  assert.equal(sanitizeEvent({ type: 'error', name: 'unhandledrejection', path: '/' }, ctx)?.name, 'unhandledrejection')
  assert.equal(sanitizeEvent({ type: 'signin_start', path: '/login' }, ctx)?.type, 'signin_start')
  assert.equal(sanitizeEvent({ type: 'signin_complete', path: '/account' }, ctx), null)            // server-only event
  assert.equal(sanitizeEvent({ type: 'pageview', path: '/analytics' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'pageview', path: '/analytics/x' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'pageview', path: '/admin/discounts' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'pageview' }, ctx), null)
  assert.equal(sanitizeEvent({ type: 'keylog', path: '/' }, ctx), null)
  assert.equal(sanitizeEvent(null, ctx), null)
  assert.equal(sanitizeEvent('x', ctx), null)
})

test('batches: size cap, bad sid, signin flag', () => {
  const { sid: _s, ...rest } = ctx
  const many = Array.from({ length: 50 }, () => ({ type: 'pageview', path: '/' }))
  assert.equal(sanitizeBatch({ sid: ctx.sid, events: many }, rest)?.rows.length, MAX_EVENTS_PER_BATCH)
  assert.equal(sanitizeBatch({ sid: 'short', events: [] }, rest), null)
  assert.equal(sanitizeBatch({ sid: 'UPPERCASE0123456789ab', events: [] }, rest), null)
  assert.equal(sanitizeBatch({ sid: ctx.sid, events: 'nope' }, rest), null)
  assert.equal(sanitizeBatch(null, rest), null)
  const b = sanitizeBatch({ sid: ctx.sid, events: [{ type: 'pageview', path: '/account', signin_return: true }, { type: 'bogus' }] }, rest)
  assert.equal(b?.signinReturn, true); assert.equal(b?.rows.length, 1)
  assert.equal(sanitizeBatch({ sid: ctx.sid, events: [{ type: 'pageview', path: '/' }] }, rest)?.signinReturn, false)
})

test('session id: reused while active, renewed after 30 minutes idle', () => {
  const mem = new Map<string, string>()
  const store = { getItem: (k: string) => mem.get(k) ?? null, setItem: (k: string, v: string) => void mem.set(k, v) }
  let n = 0
  const mk = () => idFromBytes(Uint8Array.from({ length: 20 }, (_, i) => i * 7 + ++n))
  const t0 = 1_000_000_000_000
  const a = touchSession(store, t0, mk)
  assert.match(a.id, /^[a-z0-9]{20}$/)
  assert.equal(touchSession(store, t0 + 60_000, mk).id, a.id)
  assert.equal(touchSession(store, t0 + 60_000 + SESSION_IDLE_MS - 1, mk).id, a.id)
  const later = touchSession(store, t0 + 60_000 + SESSION_IDLE_MS - 1 + SESSION_IDLE_MS + 1, mk)
  assert.notEqual(later.id, a.id)
  // storage unavailable → falls back to the in-memory state
  const broken = { getItem: () => { throw new Error('blocked') }, setItem: () => { throw new Error('blocked') } }
  const m1 = touchSession(broken, t0, mk)
  assert.equal(touchSession(broken, t0 + 1000, mk, m1).id, m1.id)
  assert.equal(readSession(null), null)
  mem.set('hk-sid', 'garbage')
  assert.equal(readSession(store), null)
  // a clock that goes backwards starts a new session instead of reusing a stale id
  const s: SessionState = { id: 'abcdefghij0123456789', last: t0 + 10_000 }
  assert.notEqual(touchSession(null, t0, mk, s).id, s.id)
})

test('zoned day bounds match UTC and Asia/Kolkata', () => {
  const now = new Date('2026-12-06T12:00:00.000Z')
  assert.equal(ymdInZone(now, 'UTC'), '2026-12-06')
  assert.equal(ymdInZone(now, 'Asia/Kolkata'), '2026-12-06')
  assert.equal(startOfZonedDay(now, 'UTC').toISOString(), '2026-12-06T00:00:00.000Z')
  assert.equal(startOfZonedDay(now, 'Asia/Kolkata').toISOString(), '2026-12-05T18:30:00.000Z')
  const late = new Date('2026-12-06T20:00:00.000Z')
  assert.equal(ymdInZone(late, 'Asia/Kolkata'), '2026-12-07')
  assert.equal(startOfZonedDay(late, 'Asia/Kolkata').toISOString(), '2026-12-06T18:30:00.000Z')
  const week = rangeForPreset('7d', 'UTC', '', '', now)
  assert.equal(week?.from.toISOString(), '2026-11-30T00:00:00.000Z')
  assert.equal(week?.to.toISOString(), '2026-12-07T00:00:00.000Z')
})

test('date range validation', () => {
  const now = Date.parse('2026-12-06T12:00:00Z')
  const q = (o: Record<string, string>) => parseRange(new URLSearchParams(o), now)
  assert.equal(q({ from: '2026-12-06T00:00:00Z', to: '2026-12-07T00:00:00Z', tz: 'Asia/Kolkata' })?.bucket, 'hour')
  assert.equal(q({ from: '2026-11-29T00:00:00Z', to: '2026-12-06T12:00:00Z' })?.bucket, 'day')
  assert.equal(q({ from: '2026-11-29T00:00:00Z', to: '2026-12-06T12:00:00Z', tz: 'Not/AZone' })?.tz, 'UTC')
  assert.equal(q({ from: '2026-11-29T00:00:00Z', to: '2026-12-06T12:00:00Z', tz: "UTC'; drop table" })?.tz, 'UTC')
  assert.equal(q({ from: '2026-12-06T00:00:00Z', to: '2026-12-05T00:00:00Z' }), null)
  assert.equal(q({ from: 'nope', to: '2026-12-05T00:00:00Z' }), null)
  assert.equal(q({ from: '2024-01-01T00:00:00Z', to: '2026-12-06T00:00:00Z' }), null)     // longer than 400 days
  assert.equal(q({ from: '2026-12-06T00:00:00Z', to: '2030-01-01T00:00:00Z' }), null)     // far future
  assert.equal(q({}), null)
  assert.equal(intParam('25', 10, 1, 100), 25); assert.equal(intParam('9999', 10, 1, 100), 100); assert.equal(intParam('-1', 10, 1, 100), 10); assert.equal(intParam(null, 10, 1, 100), 10)
})

test('time buckets follow the owner’s time zone', () => {
  // 2026-12-06 20:00 UTC is 01:30 on 7 December in India
  assert.equal(bucketKey(Date.parse('2026-12-06T20:00:00Z'), 'Asia/Kolkata', 'day'), '2026-12-07T00:00')
  assert.equal(bucketKey(Date.parse('2026-12-06T20:00:00Z'), 'Asia/Kolkata', 'hour'), '2026-12-07T01:00')
  assert.equal(bucketKey(Date.parse('2026-12-06T20:00:00Z'), 'UTC', 'day'), '2026-12-06T00:00')
  const days = bucketLabels(Date.parse('2026-12-01T00:00:00Z'), Date.parse('2026-12-04T00:00:00Z'), 'UTC', 'day')
  assert.deepEqual(days, ['2026-12-01T00:00', '2026-12-02T00:00', '2026-12-03T00:00'])
  assert.equal(bucketLabels(Date.parse('2026-12-06T00:00:00Z'), Date.parse('2026-12-07T00:00:00Z'), 'UTC', 'hour').length, 24)
  // a DST change day still has one label per wall-clock hour (no skips)
  const dst = bucketLabels(Date.parse('2026-03-08T00:00:00Z'), Date.parse('2026-03-09T00:00:00Z'), 'America/New_York', 'hour')
  assert.equal(new Set(dst).size, dst.length)
})

// ---- aggregation ----
let id = 0
const T = (iso: string) => iso
function ev(over: Partial<StoredEvent> & { type: StoredEvent['type']; sid: string; created_at: string }): StoredEvent {
  return { id: ++id, vid: null, user_id: null, name: null, path: '/', value: null, detail: null, referrer: null, utm_source: null, utm_medium: null, utm_campaign: null,
    device: null, browser: null, os: null, country: null, ...over }
}
const U1 = '11111111-1111-4111-8111-111111111111'
const U2 = '22222222-2222-4222-8222-222222222222'
const profiles: Record<string, { email: string; name: string; plan: string }> = { [U1]: { email: 'ann@example.com', name: 'Ann', plan: 'free' }, [U2]: { email: 'bob@example.com', name: 'Bob', plan: 'pro' } }
const prof = (i: string) => profiles[i]

const data: StoredEvent[] = [
  // session A: google visitor, desktop IN, reads pricing, clicks download, signs in as U1
  ev({ type: 'pageview', sid: 'a'.repeat(20), vid: 'v1', created_at: T('2026-12-06T04:00:00.000Z'), referrer: 'google.com', device: 'desktop', browser: 'Chrome', os: 'macOS', country: 'IN' }),
  ev({ type: 'section', sid: 'a'.repeat(20), vid: 'v1', created_at: T('2026-12-06T04:00:10.000Z'), name: 'pricing' }),
  ev({ type: 'click', sid: 'a'.repeat(20), vid: 'v1', created_at: T('2026-12-06T04:00:20.000Z'), name: 'download:hero' }),
  ev({ type: 'click', sid: 'a'.repeat(20), vid: 'v1', created_at: T('2026-12-06T04:00:25.000Z'), name: 'download:nav' }),
  ev({ type: 'signin_start', sid: 'a'.repeat(20), vid: 'v1', created_at: T('2026-12-06T04:01:00.000Z'), path: '/login' }),
  ev({ type: 'signin_complete', sid: 'a'.repeat(20), vid: 'v1', user_id: U1, created_at: T('2026-12-06T04:02:00.000Z'), path: '/account' }),
  ev({ type: 'pageview', sid: 'a'.repeat(20), vid: 'v1', user_id: U1, created_at: T('2026-12-06T04:02:01.000Z'), path: '/account', device: 'desktop', browser: 'Chrome', os: 'macOS', country: 'IN' }),
  ev({ type: 'leave', sid: 'a'.repeat(20), vid: 'v1', user_id: U1, created_at: T('2026-12-06T04:03:00.000Z'), path: '/account', value: 40 }),
  ev({ type: 'leave', sid: 'a'.repeat(20), vid: 'v1', created_at: T('2026-12-06T04:00:30.000Z'), path: '/', value: 20 }),
  // session B: utm campaign on mobile US, clicks get pro
  ev({ type: 'pageview', sid: 'b'.repeat(20), vid: 'v2', created_at: T('2026-12-06T10:00:00.000Z'), utm_source: 'twitter', utm_medium: 'social', utm_campaign: 'launch', referrer: 't.co', device: 'mobile', browser: 'Safari', os: 'iOS', country: 'US' }),
  ev({ type: 'click', sid: 'b'.repeat(20), vid: 'v2', created_at: T('2026-12-06T10:00:30.000Z'), name: 'checkout:pricing' }),
  ev({ type: 'scroll', sid: 'b'.repeat(20), vid: 'v2', created_at: T('2026-12-06T10:00:05.000Z'), value: 25 }),
  ev({ type: 'scroll', sid: 'b'.repeat(20), vid: 'v2', created_at: T('2026-12-06T10:00:06.000Z'), value: 50 }),
  ev({ type: 'error', sid: 'b'.repeat(20), vid: 'v2', created_at: T('2026-12-06T10:00:40.000Z'), name: 'error', detail: 'x is not a function', path: '/' }),
  // session C: direct, other day, different user later
  ev({ type: 'pageview', sid: 'c'.repeat(20), vid: 'v3', created_at: T('2026-12-05T08:00:00.000Z'), device: 'desktop', browser: 'Firefox', os: 'Windows', country: 'DE' }),
  ev({ type: 'pageview', sid: 'c'.repeat(20), vid: 'v3', created_at: T('2026-12-05T08:00:30.000Z'), path: '/privacy', device: 'desktop', browser: 'Firefox', os: 'Windows', country: 'DE' }),
  ev({ type: 'pageview', sid: 'd'.repeat(20), vid: 'v4', user_id: U2, created_at: T('2026-12-05T09:00:00.000Z'), referrer: 'google.com', device: 'desktop', browser: 'Chrome', os: 'Linux', country: 'IN' }),
  ev({ type: 'signout', sid: 'd'.repeat(20), vid: 'v4', user_id: U2, created_at: T('2026-12-05T09:05:00.000Z'), path: '/account' }),
  // outside the range under test
  ev({ type: 'pageview', sid: 'e'.repeat(20), vid: 'v5', created_at: T('2026-11-01T09:00:00.000Z'), device: 'desktop', browser: 'Chrome', os: 'macOS', country: 'FR' }),
]
const RANGE = { from: '2026-12-05T00:00:00.000Z', to: '2026-12-07T00:00:00.000Z', tz: 'UTC', bucket: 'day' as const }

test('overview numbers', () => {
  const o = overview(data, RANGE)
  assert.deepEqual(o.totals, {
    visitors: 4, sessions: 4, pageviews: 6, signed_in_users: 2, downloads: 2, download_sessions: 1, checkouts: 1, checkout_sessions: 1,
    signins: 1, signin_sessions: 1, errors: 1, avg_seconds: 30,
  })
  assert.deepEqual(o.series.map((s) => [s.t, s.pageviews]), [['2026-12-05T00:00', 3], ['2026-12-06T00:00', 3]])
  assert.deepEqual(o.sources, [{ label: 'google.com', count: 2 }, { label: '(direct)', count: 1 }, { label: 'twitter', count: 1 }])
  assert.deepEqual(o.campaigns, [{ source: 'twitter', medium: 'social', campaign: 'launch', sessions: 1 }])
  assert.deepEqual(o.countries, [{ label: 'IN', count: 2 }, { label: 'DE', count: 1 }, { label: 'US', count: 1 }])
  assert.deepEqual(o.devices, [{ label: 'desktop', count: 3 }, { label: 'mobile', count: 1 }])
  assert.deepEqual(o.pages[0], { path: '/', views: 4, sessions: 4, avg_seconds: 20 })
  assert.deepEqual(o.clicks.map((c) => [c.name, c.clicks, c.sessions]), [['download:hero', 1, 1], ['download:nav', 1, 1], ['checkout:pricing', 1, 1], ['signin_complete', 1, 1], ['signin_start', 1, 1], ['signout', 1, 1]].sort((a, b) => (b[1] as number) - (a[1] as number) || ((a[0] as string) < (b[0] as string) ? -1 : 1)))
  assert.deepEqual(o.scroll, [{ label: '25', count: 1 }, { label: '50', count: 1 }])
  assert.deepEqual(o.funnel.map((f) => f.sessions), [4, 1, 1, 1, 1])
  assert.equal(o.errors[0].detail, 'x is not a function')
})

test('overview of an empty range is all zeros, not an error', () => {
  const o = overview([], RANGE)
  assert.equal(o.totals.sessions, 0); assert.equal(o.totals.avg_seconds, null); assert.equal(o.series.length, 2); assert.deepEqual(o.pages, [])
})

test('feed, users and per-user timeline', () => {
  const a = activity(data, RANGE, null, 5, prof)
  assert.equal(a.length, 6)                                   // limit + 1
  assert.ok(a.every((r) => r.type !== 'scroll' && r.type !== 'leave'))
  assert.ok(a[0].id > a[1].id)
  const page2 = activity(data, RANGE, a[4].id, 5, prof)
  assert.ok(page2.every((r) => r.id < a[4].id))
  const u = users(data, '', 0, 10, prof)
  assert.equal(u.total, 2)
  assert.equal(u.rows[0].user_id, U1)                          // most recent first
  assert.equal(u.rows[0].events, 3)
  assert.equal(users(data, 'BOB@', 0, 10, prof).rows[0].user_id, U2)
  assert.equal(users(data, '%', 0, 10, prof).total, 0)         // a "%" is literal, not a wildcard
  assert.equal(users(data, U1, 0, 10, prof).total, 1)
  const t = timeline(data, U1, null, 50, prof)
  assert.equal(t.user?.email, 'ann@example.com')
  assert.equal(t.rows.length, 8 - 1)                           // 7 non-noise events of session A (leave excluded)
  assert.equal(t.rows.filter((r) => !r.signed_in).length, 5)   // earlier, signed-out events of the same session
  assert.ok(t.rows.every((r) => r.sid === 'a'.repeat(20)))     // other sessions never leak in
})

import { plural, fmtRate, fmtDuration, fmtAgo, flag, clickLabel, describe, niceTicks, bucketLabel } from './format.ts'

test('display helpers', () => {
  assert.equal(plural(1, 'session'), '1 session'); assert.equal(plural(2, 'session'), '2 sessions'); assert.equal(fmtRate(1, 3), '33%'); assert.equal(fmtRate(1, 40), '2.5%'); assert.equal(fmtRate(5, 0), '–'); assert.equal(fmtRate(9, 3), '100%'); assert.equal(fmtRate(0, 10), '0%')
  assert.equal(fmtDuration(75), '1m 15s'); assert.equal(fmtDuration(9), '9s'); assert.equal(fmtDuration(null), '–'); assert.equal(fmtDuration(3700), '1h 01m')
  const now = Date.parse('2026-12-06T12:00:00Z')
  assert.equal(fmtAgo('2026-12-06T11:59:50Z', now), 'just now'); assert.equal(fmtAgo('2026-12-06T11:30:00Z', now), '30 min ago'); assert.equal(fmtAgo('2026-12-06T09:00:00Z', now), '3 h ago')
  assert.equal(flag('IN'), '🇮🇳'); assert.equal(flag(null), '🌐'); assert.equal(flag('xx'), '🌐')
  assert.deepEqual(clickLabel('download:hero'), { group: 'download', label: 'hero', kind: 'download' })
  assert.equal(clickLabel('signin_start').label, 'sign-in started')
  assert.equal(describe({ type: 'click', name: 'faq:slow', path: '/', detail: null, value: null }), 'opened faq “slow”')
  assert.equal(describe({ type: 'click', name: 'download:hero', path: '/', detail: null, value: null }), 'clicked download (hero)')
  assert.equal(describe({ type: 'pageview', name: null, path: '/pricing', detail: null, value: null }), 'viewed /pricing')
  assert.deepEqual(niceTicks(0), [0, 1]); assert.deepEqual(niceTicks(7), [0, 2, 4, 6, 8]); assert.deepEqual(niceTicks(100), [0, 50, 100])
  assert.ok(niceTicks(1234).at(-1)! >= 1234)
  assert.equal(bucketLabel('2026-12-06T14:00', 'hour'), '14:00'); assert.equal(bucketLabel('2026-12-06T00:00', 'day'), '6 Dec')
})
