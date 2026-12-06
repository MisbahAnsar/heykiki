import 'server-only'
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { paginate } from './paginate.ts'
import type { ActivityPage, ActivityRow, AnalyticsStore, EventRow, Overview, RangeQuery, TimelinePage, TimelineRow, UserRow, UsersPage } from './types.ts'

/** Production store: the Supabase Postgres tables and analytics_* functions from supabase/migrations/0002_analytics.sql.
 * Uses the SECRET key (server only), which is the only role allowed to touch them. Never import this from client code. */
export function supabaseStore(url: string, secretKey: string): AnalyticsStore {
  const db: SupabaseClient = createClient(url, secretKey, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } })

  async function rpc<T>(fn: string, args: Record<string, unknown>): Promise<T> {
    const { data, error } = await db.rpc(fn, args)
    if (error) throw new Error(`analytics: ${fn} failed (${error.code ?? 'error'}): ${error.message}`)
    return data as T
  }

  return {
    kind: 'supabase',
    async salt(day) {
      return rpc<string>('analytics_salt', { p_day: day })
    },
    async insert(rows: EventRow[]) {
      if (rows.length === 0) return
      const { error } = await db.from('analytics_events').insert(rows)
      if (error) throw new Error(`analytics: insert failed (${error.code ?? 'error'}): ${error.message}`)
    },
    async overview(q: RangeQuery) {
      return rpc<Overview>('analytics_overview', { p_from: q.from, p_to: q.to, p_tz: q.tz, p_bucket: q.bucket })
    },
    async activity(q, before, limit): Promise<ActivityPage> {
      const rows = await rpc<ActivityRow[]>('analytics_activity', { p_from: q.from, p_to: q.to, p_before: before, p_limit: limit })
      return paginate(rows, limit)
    },
    async users(search, offset, limit): Promise<UsersPage> {
      return rpc<{ total: number; rows: UserRow[] }>('analytics_users', { p_q: search, p_offset: offset, p_limit: limit })
    },
    async timeline(userId, before, limit): Promise<TimelinePage> {
      const r = await rpc<{ user: UserRow | null; rows: TimelineRow[] }>('analytics_timeline', { p_user: userId, p_before: before, p_limit: limit })
      const p = paginate(r.rows, limit)
      return { user: r.user, rows: p.rows, next: p.next }
    },
    async purge(keepDays) {
      await rpc('analytics_purge', { p_keep_days: keepDays })
    },
  }
}
