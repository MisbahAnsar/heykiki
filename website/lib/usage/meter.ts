// Turning a plan's limits into counters, and a full counter into the 429 the app understands.
import { createHash, createHmac } from 'node:crypto'
import { json } from '../http.ts'
import { SCREEN_VISION_ENABLED, type Bucket, type LimitTier, type TierLimits } from '../limits.ts'
import type { Counter, UsageStore } from './store.ts'

export type Period = 'minute' | 'day' | 'month'
export type LimitBucket = Bucket | 'burst'

const DAY = 86_400_000

export const sha256 = (text: string) => createHash('sha256').update(text).digest('hex')

type Env = Record<string, string | undefined>

/**
 * An address as a counter name: an HMAC keyed by a server-only secret, so the stored value can't be turned back into
 * the address by hashing every IPv4 address. IP_HASH_SECRET if set, else the Supabase secret key (or another server
 * key). Changing the secret only restarts the per-address counts.
 */
export function ipSubject(ip: string, env: Env = process.env): string {
  const secret = [env.IP_HASH_SECRET, env.SUPABASE_SECRET_KEY, env.CARTESIA_API_KEY, env.OPENAI_API_KEY]
    .map((v) => (v ?? '').trim()).find((v) => v.length >= 16)
  const digest = secret
    ? createHmac('sha256', secret).update(`heykiki-ip:${ip}`).digest('hex')
    : sha256(`heykiki-ip:${ip}`)
  return `ip-${digest}`
}

/** Whose counters: the licence once Dodo has confirmed it (its key hashed), otherwise the caller's address (keyed hash). */
export function usageSubject(ent: { instance?: string; keyHash?: string }, ip: string, env: Env = process.env): string {
  return ent.instance && ent.keyHash ? ent.keyHash : ipSubject(ip, env)
}

// Days and months are UTC, so nobody can gain quota by changing their clock; the app shows the reset in local time.
export const dayKey = (d: Date) => d.toISOString().slice(0, 10)
export const monthKey = (d: Date) => d.toISOString().slice(0, 7)
export const nextDay = (d: Date) => new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1))
export const nextMonth = (d: Date) => new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1))
const nextMinute = (d: Date) => new Date((Math.floor(d.getTime() / 60_000) + 1) * 60_000)

export function periodCounters(bucket: Bucket, amount: number, caps: { day: number; month: number }, now: Date): Counter[] {
  return [
    { key: `${bucket}:d:${dayKey(now)}`, amount, limit: caps.day, expiresAt: nextDay(now).getTime() + 2 * DAY },
    { key: `${bucket}:m:${monthKey(now)}`, amount, limit: caps.month, expiresAt: nextMonth(now).getTime() + 2 * DAY },
  ]
}

const TITLES: Record<LimitBucket, string> = { chat: 'chat', vision: 'screen vision', voice: 'voice', burst: 'request' }

export function limitResponse(bucket: LimitBucket, period: Period, tier: LimitTier | 'preview', now: Date): Response {
  const resetAt = period === 'minute' ? nextMinute(now) : period === 'day' ? nextDay(now) : nextMonth(now)
  const error = bucket === 'burst' ? 'Too many requests in a minute'
    : `${period === 'day' ? 'Daily' : 'Monthly'} ${TITLES[bucket]} limit reached`
  return json(429, { error, code: 'limit_reached', bucket, period, plan: tier, remaining: 0, resetAt: resetAt.toISOString() })
}

export type Spent = { ok: true; refund: () => Promise<void> } | { ok: false; response: Response }

/** Counts one request (or `amount` characters) against the minute, day and month, all or nothing. */
export async function spend(store: UsageStore, subject: string, input: {
  bucket: Bucket
  tier: LimitTier
  limits: TierLimits
  amount: number
  burst: { name: string; perMinute: number }
  now: Date
}): Promise<Spent> {
  const { bucket, tier, limits, amount, burst, now } = input
  const minute: Counter = {
    key: `burst-${burst.name}:${Math.floor(now.getTime() / 60_000)}`, amount: 1, limit: burst.perMinute,
    expiresAt: nextMinute(now).getTime() + 60_000,
  }
  const counters = [minute, ...periodCounters(bucket, amount, limits[bucket], now)]
  const result = await store.consume(subject, counters)
  if (!result.ok) {
    if (result.index === 0) return { ok: false, response: limitResponse('burst', 'minute', tier, now) }
    return { ok: false, response: limitResponse(bucket, result.index === 1 ? 'day' : 'month', tier, now) }
  }
  // A failed request gives back what it took, but still counts towards the minute.
  return { ok: true, refund: () => store.refund(subject, counters.slice(1)).catch(() => {}) }
}

export type BucketUsage = {
  day: { used: number; limit: number; resetAt: string }
  month: { used: number; limit: number; resetAt: string }
}

export async function usageSummary(store: UsageStore, subject: string, limits: TierLimits, now: Date): Promise<Record<Bucket, BucketUsage>> {
  const buckets: Bucket[] = ['chat', 'vision', 'voice']
  const keys = buckets.flatMap((b) => [`${b}:d:${dayKey(now)}`, `${b}:m:${monthKey(now)}`])
  const used = await store.read(subject, keys)
  // While screen vision is paused it stays in the answer (apps up to 1.0.0 (15) read it) as 0 of 0, whatever was
  // counted before the pause.
  const count = (b: Bucket, n: number) => (b === 'vision' && !SCREEN_VISION_ENABLED ? 0 : n)
  return Object.fromEntries(buckets.map((b, i) => [b, {
    day: { used: count(b, used[i * 2]), limit: limits[b].day, resetAt: nextDay(now).toISOString() },
    month: { used: count(b, used[i * 2 + 1]), limit: limits[b].month, resetAt: nextMonth(now).toISOString() },
  }])) as Record<Bucket, BucketUsage>
}
