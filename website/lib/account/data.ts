import 'server-only'
import { getAuthUser } from '@/lib/analytics/auth'
import { isOwner, ownerAllowlist } from '@/lib/analytics/allowlist'
import { supabaseConfigured } from '@/lib/supabase/env'
import { createClient } from '@/lib/supabase/server'
import { createAdminClient } from '@/lib/supabase/admin'
import {
  ACCOUNT_FEATURES,
  daysLeftInUtcMonth,
  summariseSite,
  utcMonthLabel,
  voiceCap,
  type Plan,
  type RawAccountEvent,
  type SiteStats,
} from './stats.ts'

export type AccountView = {
  id: string
  name: string
  email: string
  avatar: string
  plan: Plan
  memberSince: string | null
  lastSignIn: string | null
  lastSeen: string | null
  isOwner: boolean
  site: SiteStats | null
  siteLoaded: boolean
  voice: { cap: number | null; month: string; daysLeft: number }
  features: typeof ACCOUNT_FEATURES
}

const EVENT_COLS = 'id, type, name, path, created_at, country, device, sid' as const

function asPlan(v: unknown): Plan {
  return v === 'pro' ? 'pro' : 'free'
}

function metaString(meta: Record<string, unknown>, ...keys: string[]): string {
  for (const k of keys) {
    const v = meta[k]
    if (typeof v === 'string' && v.trim()) return v.trim()
  }
  return ''
}

function parseEvents(rows: unknown): RawAccountEvent[] {
  if (!Array.isArray(rows)) return []
  const out: RawAccountEvent[] = []
  for (const row of rows) {
    if (!row || typeof row !== 'object') continue
    const r = row as Record<string, unknown>
    if (typeof r.type !== 'string' || typeof r.created_at !== 'string') continue
    out.push({
      id: typeof r.id === 'number' ? r.id : undefined,
      type: r.type,
      name: typeof r.name === 'string' ? r.name : null,
      path: typeof r.path === 'string' ? r.path : null,
      created_at: r.created_at,
      country: typeof r.country === 'string' ? r.country : null,
      device: typeof r.device === 'string' ? r.device : null,
      sid: typeof r.sid === 'string' ? r.sid : null,
    })
  }
  return out
}

/** Load the signed-in person's dashboard. Null means nobody is signed in. */
export async function loadAccount(): Promise<AccountView | null> {
  const auth = await getAuthUser()
  if (!auth) return null

  const now = new Date()
  let name = ''
  let avatar = ''
  let lastSignIn: string | null = null
  let memberSince: string | null = null
  let lastSeen: string | null = null
  let plan: Plan = 'free'

  if (supabaseConfigured) {
    try {
      const supabase = await createClient()
      const { data } = await supabase.auth.getUser()
      const u = data.user
      if (u && u.id === auth.id) {
        const meta = (u.user_metadata ?? {}) as Record<string, unknown>
        name = metaString(meta, 'full_name', 'name')
        avatar = metaString(meta, 'avatar_url', 'picture')
        lastSignIn = u.last_sign_in_at ?? null
        memberSince = u.created_at ?? null
      }
    } catch {
      /* cookie session may be a local preview */
    }
  }

  let site: SiteStats | null = null
  let siteLoaded = false
  // Decided from the verified session user only (not the middleware header), so a forged header cannot unlock analytics.
  const owner = isOwner(auth, ownerAllowlist())

  const admin = createAdminClient()
  if (admin) {
    try {
      const [profileRes, eventsRes] = await Promise.all([
        admin.from('profiles').select('plan, created_at, last_seen_at, email, full_name, avatar_url').eq('id', auth.id).maybeSingle(),
        // Website analytics are owner-only: never read analytics_events for anyone else.
        owner
          ? admin.from('analytics_events').select(EVENT_COLS).eq('user_id', auth.id).order('created_at', { ascending: false }).limit(500)
          : Promise.resolve({ data: null, error: { message: 'owner only' } }),
      ])

      const profile = profileRes.data as {
        plan?: string
        created_at?: string
        last_seen_at?: string
        email?: string | null
        full_name?: string | null
        avatar_url?: string | null
      } | null

      if (profile) {
        plan = asPlan(profile.plan)
        memberSince = profile.created_at ?? memberSince
        lastSeen = profile.last_seen_at ?? null
        if (!name && profile.full_name) name = profile.full_name
        if (!avatar && profile.avatar_url) avatar = profile.avatar_url
        const seen = new Date().toISOString()
        void admin.from('profiles').update({
          last_seen_at: seen,
          email: auth.email ?? profile.email,
          full_name: name || profile.full_name,
          avatar_url: avatar || profile.avatar_url,
        }).eq('id', auth.id)
        lastSeen = seen
      } else {
        const row = {
          id: auth.id,
          email: auth.email,
          full_name: name || null,
          avatar_url: avatar || null,
          last_seen_at: now.toISOString(),
        }
        const inserted = await admin.from('profiles').insert(row).select('plan, created_at, last_seen_at').maybeSingle()
        if (inserted.data) {
          plan = asPlan(inserted.data.plan)
          memberSince = inserted.data.created_at ?? memberSince
          lastSeen = inserted.data.last_seen_at ?? now.toISOString()
        }
      }

      if (!eventsRes.error) {
        site = summariseSite(parseEvents(eventsRes.data), now)
        siteLoaded = true
      }
    } catch {
      /* dashboard still renders without site stats */
    }
  } else if (supabaseConfigured) {
    try {
      const supabase = await createClient()
      const { data: profile } = await supabase.from('profiles').select('plan, created_at, last_seen_at, full_name, avatar_url').eq('id', auth.id).maybeSingle()
      if (profile) {
        plan = asPlan(profile.plan)
        memberSince = profile.created_at ?? memberSince
        lastSeen = profile.last_seen_at ?? null
        if (!name && profile.full_name) name = profile.full_name
        if (!avatar && profile.avatar_url) avatar = profile.avatar_url
      }
    } catch {
      /* profile is optional; the page still renders */
    }
  }

  if (!name && auth.email) name = auth.email.split('@')[0] ?? ''

  return {
    id: auth.id,
    name,
    email: auth.email ?? '',
    avatar,
    plan,
    memberSince,
    lastSignIn,
    lastSeen,
    isOwner: owner,
    site,
    siteLoaded,
    voice: { cap: voiceCap(plan), month: utcMonthLabel(now), daysLeft: daysLeftInUtcMonth(now) },
    features: ACCOUNT_FEATURES,
  }
}

/** Local-only filled activity so the dashboard layout can be checked without a production session. */
export function withPreviewStats(account: AccountView, now = new Date()): AccountView {
  const iso = (daysAgo: number, hour: number) => {
    const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() - daysAgo, hour))
    return d.toISOString()
  }
  const rows: RawAccountEvent[] = [
    { type: 'pageview', name: null, path: '/account', created_at: iso(0, 10), country: 'IN', device: 'desktop', sid: 's1' },
    { type: 'click', name: 'nav:account', path: '/account', created_at: iso(0, 10), country: 'IN', device: 'desktop', sid: 's1' },
    { type: 'pageview', name: null, path: '/', created_at: iso(1, 9), country: 'IN', device: 'desktop', sid: 's2' },
    { type: 'pageview', name: null, path: '/', created_at: iso(1, 9), country: 'IN', device: 'mobile', sid: 's3' },
    { type: 'click', name: 'download:hero', path: '/', created_at: iso(1, 9), country: 'IN', device: 'desktop', sid: 's2' },
    { type: 'pageview', name: null, path: '/pricing', created_at: iso(4, 16), country: 'IN', device: 'desktop', sid: 's4' },
    { type: 'signin_complete', name: 'signin_complete', path: '/account', created_at: iso(8, 8), country: 'IN', device: 'desktop', sid: 's5' },
  ]
  return {
    ...account,
    memberSince: account.memberSince ?? iso(40, 8),
    lastSignIn: account.lastSignIn ?? iso(0, 9),
    lastSeen: account.lastSeen ?? iso(0, 10),
    siteLoaded: true,
    site: summariseSite(rows, now),
  }
}
