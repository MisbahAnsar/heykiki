// Shared shapes for website analytics. Pure types + constants: safe to import from the browser and the server.
// NOTE: files in lib/analytics use RELATIVE imports with ".ts" so `node --test` can run them without a bundler.

/** Everything the collector accepts. Anything else is dropped. */
export const EVENT_TYPES = ['pageview', 'click', 'section', 'scroll', 'leave', 'signin_start', 'signin_complete', 'signout', 'error'] as const
export type EventType = (typeof EVENT_TYPES)[number]

export type Device = 'desktop' | 'mobile' | 'tablet'

/** One row of public.analytics_events as the collector writes it (id and created_at are set by the database). */
export type EventRow = {
  sid: string
  vid: string | null
  user_id: string | null
  type: EventType
  name: string | null
  path: string | null
  value: number | null
  detail: string | null
  referrer: string | null
  utm_source: string | null
  utm_medium: string | null
  utm_campaign: string | null
  device: Device | null
  browser: string | null
  os: string | null
  country: string | null
  /** Set by the database; the dev in-memory store sets it itself. */
  created_at?: string
  id?: number
}

/** What the browser sends (before the server validates it). Every field is untrusted. */
export type RawEvent = {
  type?: unknown
  name?: unknown
  path?: unknown
  value?: unknown
  detail?: unknown
  referrer?: unknown
  utm_source?: unknown
  utm_medium?: unknown
  utm_campaign?: unknown
  signin_return?: unknown
}
export type RawBatch = { sid?: unknown; events?: unknown }

// ---- dashboard payloads (what the owner-only routes return) ----

export type RangeQuery = { from: string; to: string; tz: string; bucket: 'hour' | 'day' }

export type Totals = {
  visitors: number
  sessions: number
  pageviews: number
  signed_in_users: number
  downloads: number
  download_sessions: number
  checkouts: number
  checkout_sessions: number
  signins: number
  signin_sessions: number
  errors: number
  avg_seconds: number | null
}
export type SeriesPoint = { t: string; pageviews: number; visitors: number; sessions: number; downloads: number; checkouts: number; signins: number }
export type PageRow = { path: string; views: number; sessions: number; avg_seconds: number | null }
export type CountRow = { label: string; count: number }
export type CampaignRow = { source: string; medium: string; campaign: string; sessions: number }
export type ClickRow = { name: string; clicks: number; sessions: number }
export type ErrorRow = { name: string; detail: string; path: string; count: number; last_seen: string }
export type FunnelStep = { key: 'visit' | 'pricing' | 'download' | 'checkout' | 'signin'; label: string; sessions: number }
export type Overview = {
  totals: Totals
  series: SeriesPoint[]
  pages: PageRow[]
  sources: CountRow[]
  campaigns: CampaignRow[]
  countries: CountRow[]
  devices: CountRow[]
  browsers: CountRow[]
  systems: CountRow[]
  clicks: ClickRow[]
  scroll: CountRow[]
  errors: ErrorRow[]
  funnel: FunnelStep[]
}

export type ActivityRow = {
  id: number
  created_at: string
  type: EventType
  name: string | null
  path: string | null
  value: number | null
  detail: string | null
  sid: string
  user_id: string | null
  email: string | null
  country: string | null
  device: string | null
}
export type ActivityPage = { rows: ActivityRow[]; next: number | null }

export type UserRow = { user_id: string; email: string | null; name: string | null; plan: string | null; first_seen: string; last_seen: string; events: number; sessions: number }
export type UsersPage = { rows: UserRow[]; total: number }
export type TimelineRow = ActivityRow & { signed_in: boolean }
export type TimelinePage = { user: UserRow | null; rows: TimelineRow[]; next: number | null }

/** Storage behind the collector and the dashboard. Two implementations: Supabase (production) and an in-memory one for local dev. */
export interface AnalyticsStore {
  readonly kind: 'supabase' | 'memory'
  salt(day: string): Promise<string>
  insert(rows: EventRow[]): Promise<void>
  overview(q: RangeQuery): Promise<Overview>
  activity(q: { from: string; to: string }, before: number | null, limit: number): Promise<ActivityPage>
  users(search: string, offset: number, limit: number): Promise<UsersPage>
  timeline(userId: string, before: number | null, limit: number): Promise<TimelinePage>
  purge(keepDays: number): Promise<void>
}
