// Usage counters. Production keeps them in Supabase (supabase/migrations/0003_usage.sql) so every server
// instance sees the same numbers; without Supabase they live in memory, which is only good for local development
// (each serverless instance would count on its own). A counter is named by the SHA-256 of a licence key, never
// the key itself.

export type Counter = {
  /** e.g. "vision:d:2026-12-13". */
  key: string
  amount: number
  limit: number
  /** When the row can be thrown away (ms since 1970). */
  expiresAt: number
}

export type ConsumeResult = { ok: true; used: number[] } | { ok: false; index: number; used: number[] }

export interface UsageStore {
  readonly kind: 'supabase' | 'memory'
  /**
   * The shared (Supabase) store on its own: it throws when the database fails instead of counting in memory. Set only
   * on a store that has a database behind it. Anything that spends money (OpenAI chat) counts here and refuses
   * when it is missing, because a count kept per server instance can be dodged.
   */
  readonly strict?: UsageStore
  /** Adds every counter's amount, or none of them when one would pass its limit (`index` says which). */
  consume(subject: string, counters: Counter[]): Promise<ConsumeResult>
  /** Gives the amounts back (the request failed on our side). */
  refund(subject: string, counters: Counter[]): Promise<void>
  read(subject: string, keys: string[]): Promise<number[]>
}

export function memoryUsageStore(now: () => number = Date.now): UsageStore {
  const rows = new Map<string, { used: number; expiresAt: number }>()
  const id = (subject: string, key: string) => `${subject}|${key}`
  const used = (subject: string, key: string) => {
    const row = rows.get(id(subject, key))
    return row && row.expiresAt > now() ? row.used : 0
  }
  const prune = () => {
    if (rows.size < 5_000) return
    for (const [k, row] of rows) if (row.expiresAt <= now()) rows.delete(k)
  }
  return {
    kind: 'memory',
    async consume(subject, counters) {
      prune()
      const before = counters.map((c) => used(subject, c.key))
      const index = counters.findIndex((c, i) => before[i] + c.amount > c.limit)
      if (index >= 0) return { ok: false, index, used: before }
      counters.forEach((c, i) => rows.set(id(subject, c.key), { used: before[i] + c.amount, expiresAt: c.expiresAt }))
      return { ok: true, used: counters.map((c, i) => before[i] + c.amount) }
    },
    async refund(subject, counters) {
      for (const c of counters) {
        const row = rows.get(id(subject, c.key))
        if (row) row.used = Math.max(0, row.used - c.amount)
      }
    },
    async read(subject, keys) {
      return keys.map((key) => used(subject, key))
    },
  }
}

export type Rpc = (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { code?: string; message: string } | null }>

export function supabaseUsageStore(rpc: Rpc): UsageStore {
  async function call(fn: string, args: Record<string, unknown>): Promise<unknown> {
    const { data, error } = await rpc(fn, args)
    if (error) throw new Error(`usage: ${fn} failed (${error.code ?? 'error'}): ${error.message}`)
    return data
  }
  const rows = (counters: Counter[]) =>
    counters.map((c) => ({ key: c.key, amount: c.amount, limit: c.limit, expires_at: new Date(c.expiresAt).toISOString() }))
  return {
    kind: 'supabase',
    async consume(subject, counters) {
      const data = (await call('usage_consume', { p_subject: subject, p_counters: rows(counters) })) as
        { ok?: boolean; index?: number; used?: number[] } | null
      if (!data || typeof data.ok !== 'boolean' || !Array.isArray(data.used)) throw new Error('usage: unexpected reply')
      return data.ok ? { ok: true, used: data.used } : { ok: false, index: data.index ?? 0, used: data.used }
    },
    async refund(subject, counters) {
      await call('usage_refund', { p_subject: subject, p_counters: rows(counters) })
    },
    async read(subject, keys) {
      const data = (await call('usage_read', { p_subject: subject, p_keys: keys })) as number[] | null
      return keys.map((_, i) => Number(data?.[i] ?? 0))
    },
  }
}

/** If the database is down or not migrated yet, keep serving paying customers from memory and say so in the log. */
export function withFallback(primary: UsageStore, fallback: UsageStore): UsageStore {
  const failed = (e: unknown) => console.error('usage store unavailable, counting in memory:', e instanceof Error ? e.message : 'error')
  return {
    kind: primary.kind,
    strict: primary,
    consume: (s, c) => primary.consume(s, c).catch((e) => { failed(e); return fallback.consume(s, c) }),
    refund: (s, c) => primary.refund(s, c).catch((e) => { failed(e); return fallback.refund(s, c) }),
    read: (s, k) => primary.read(s, k).catch((e) => { failed(e); return fallback.read(s, k) }),
  }
}

let cached: Promise<UsageStore> | undefined

/** The store for this server: Supabase when NEXT_PUBLIC_SUPABASE_URL and SUPABASE_SECRET_KEY are set, else memory. */
export function usageStore(env: Record<string, string | undefined> = process.env): Promise<UsageStore> {
  cached ??= (async () => {
    const url = (env.NEXT_PUBLIC_SUPABASE_URL ?? '').trim()
    const key = (env.SUPABASE_SECRET_KEY ?? '').trim()
    if (url.startsWith('https://') && key.length > 20) {
      const { createClient } = await import('@supabase/supabase-js')
      const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } })
      return withFallback(supabaseUsageStore((fn, args) => db.rpc(fn, args)), memoryUsageStore())
    }
    if (env.NODE_ENV === 'production') console.warn('usage limits are counted in memory: set SUPABASE_SECRET_KEY to enforce them across instances')
    return memoryUsageStore()
  })()
  return cached
}
