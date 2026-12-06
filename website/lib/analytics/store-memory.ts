// DEV-ONLY in-memory store, used by `next dev` when no SUPABASE_SECRET_KEY is set so the whole feature can be tried
// without a database. It is never imported in production builds (see store.ts) and keeps nothing on disk.
import * as agg from './aggregate.ts'
import { paginate } from './paginate.ts'
import type { AnalyticsStore, EventRow } from './types.ts'

type Mem = { events: agg.StoredEvent[]; nextId: number; salts: Map<string, string>; profiles: Map<string, agg.Profile> }
const g = globalThis as unknown as { __hkAnalyticsMem?: Mem }   // survives hot reloads and is shared by all route bundles
const mem = (): Mem => (g.__hkAnalyticsMem ??= { events: [], nextId: 1, salts: new Map(), profiles: new Map() })

/** Dev helper: lets the dev sign-in simulation show an e-mail for a user id in the dashboard. */
export function rememberProfile(id: string, email: string) {
  mem().profiles.set(id, { email, name: email.split('@')[0], plan: 'free' })
}

export function memoryStore(): AnalyticsStore {
  const prof = (id: string) => mem().profiles.get(id)
  return {
    kind: 'memory',
    async salt(day) {
      const m = mem()
      let s = m.salts.get(day)
      if (!s) { s = crypto.randomUUID().replace(/-/g, '') + crypto.randomUUID().replace(/-/g, ''); m.salts.set(day, s) }
      return s
    },
    async insert(rows: EventRow[]) {
      const m = mem()
      for (const r of rows) m.events.push({ ...r, id: m.nextId++, created_at: r.created_at ?? new Date().toISOString() })
      if (m.events.length > 20000) m.events.splice(0, m.events.length - 20000)
    },
    async overview(q) { return agg.overview(mem().events, q) },
    async activity(q, before, limit) { return paginate(agg.activity(mem().events, q, before, limit, prof), limit) },
    async users(search, offset, limit) { return agg.users(mem().events, search, offset, limit, prof) },
    async timeline(userId, before, limit) {
      const t = agg.timeline(mem().events, userId, before, limit, prof)
      const p = paginate(t.rows, limit)
      return { user: t.user, rows: p.rows, next: p.next }
    },
    async purge(keepDays) {
      const m = mem()
      const cutoff = Date.now() - keepDays * 86_400_000
      m.events = m.events.filter((e) => Date.parse(e.created_at) >= cutoff)
    },
  }
}
