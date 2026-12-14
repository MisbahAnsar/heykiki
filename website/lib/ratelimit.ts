// Two rate limiters. `rateLimited` is in memory: fine for one server, but on serverless it resets per instance, so it is
// only a first speed bump. `sharedRateLimited` counts in the shared usage store (Supabase in production), so the limit
// holds across every instance; if the store is unavailable it falls back to memory (see usage/store.ts).
import type { UsageStore } from './usage/store.ts'

const hits = new Map<string, number[]>()

export function rateLimited(bucket: string, key: string, max: number, windowMs = 60_000): boolean {
  const id = `${bucket}:${key}`
  const now = Date.now()
  const recent = (hits.get(id) ?? []).filter((t) => now - t < windowMs)
  if (recent.length >= max) { hits.set(id, recent); return true }
  recent.push(now)
  hits.set(id, recent)
  if (hits.size > 5000) hits.clear()
  return false
}

/** At most `max` calls a minute for `subject` (an address's keyed hash) in `bucket`, counted across instances. */
export async function sharedRateLimited(store: UsageStore | null, bucket: string, subject: string, max: number, nowMs = Date.now()): Promise<boolean> {
  if (!store) return false
  const minute = Math.floor(nowMs / 60_000)
  const result = await store.consume(subject, [{ key: `rl-${bucket}:${minute}`, amount: 1, limit: max, expiresAt: (minute + 2) * 60_000 }]).catch(() => null)
  return result ? !result.ok : false
}

export function clientIp(req: Request): string {
  return req.headers.get('x-forwarded-for')?.split(',')[0]?.trim() || 'local'
}
