'use client'

import { useEffect, useMemo, useState } from 'react'
import Link from 'next/link'
import { GhostMark } from '../GhostMark'
import { clickLabel, flag, fmtDuration, fmtInt, fmtRate, plural } from '@/lib/analytics/format'
import { rangeForPreset, TZ_COOKIE, validTimeZone, ymdInZone, type RangePreset } from '@/lib/analytics/range'
import type { Overview, SeriesPoint } from '@/lib/analytics/types'
import { ActivityFeed } from './ActivityFeed'
import { TimeChart } from './TimeChart'
import { UsersPanel } from './UsersPanel'
import { useApi } from './useApi'
import { BarList, Empty, ErrorBox, Panel, Pill, Skeleton, Stat, Table, Td } from './ui'

type Preset = RangePreset
const PRESETS: { key: Preset; label: string }[] = [
  { key: 'today', label: 'Today' },
  { key: '7d', label: '7 days' },
  { key: '30d', label: '30 days' },
  { key: 'custom', label: 'Custom' },
]
const btn = 'cursor-pointer disabled:cursor-not-allowed'
const METRICS = [
  { key: 'pageviews', label: 'Page views', color: '#ff7d1f' },
  { key: 'visitors', label: 'Visitors', color: '#2f7bf2' },
  { key: 'sessions', label: 'Sessions', color: '#8d5cf0' },
  { key: 'downloads', label: 'Downloads', color: '#1fb866' },
  { key: 'checkouts', label: 'Get Pro', color: '#ff5c9d' },
  { key: 'signins', label: 'Sign-ins', color: '#17b3a6' },
] as const
const FUNNEL_LABEL: Record<Overview['funnel'][number]['key'], string> = {
  visit: 'Visited the site',
  pricing: 'Saw pricing',
  download: 'Clicked download',
  checkout: 'Clicked Get Pro',
  signin: 'Signed in',
}

const shell = 'mx-auto w-full max-w-[1360px] px-4 sm:px-6'
const addDays = (d: Date, n: number) => new Date(d.getTime() + n * 86_400_000)

const regionNames = typeof Intl !== 'undefined' && 'DisplayNames' in Intl ? new Intl.DisplayNames(['en'], { type: 'region' }) : null
const country = (c: string) => (c === 'unknown' ? 'Unknown' : (() => { try { return regionNames?.of(c) ?? c } catch { return c } })())

function seriesOf(o: Overview | null, key: Exclude<keyof SeriesPoint, 't'>): number[] | undefined {
  if (!o) return undefined
  return o.series.map((s) => s[key])
}

/** Last bucket vs the one before it, for KPI subcopy. */
function vsPrevious(values: number[] | undefined, unit: string): string | undefined {
  if (!values || values.length < 2) return undefined
  const last = values[values.length - 1] ?? 0
  const prev = values[values.length - 2] ?? 0
  if (prev === 0) return `${fmtInt(last)} last ${unit}`
  const pct = ((last - prev) / prev) * 100
  const n = Math.abs(pct) >= 10 ? Math.round(pct) : Number(pct.toFixed(1))
  const sign = n > 0 ? '+' : ''
  return `${sign}${n}% vs previous ${unit}`
}

export function Dashboard({ storeKind, initialOverview = null, initialQs = '', initialTz = '' }: {
  storeKind: 'supabase' | 'memory' | 'none'
  initialOverview?: Overview | null
  initialQs?: string
  initialTz?: string
}) {
  const [preset, setPreset] = useState<Preset>('7d')
  const [tz, setTz] = useState(initialTz)
  const todayStr = tz ? ymdInZone(new Date(), tz) : ''
  const [cFrom, setCFrom] = useState(() => (initialTz ? ymdInZone(addDays(new Date(), -13), initialTz) : ''))
  const [cTo, setCTo] = useState(() => (initialTz ? ymdInZone(new Date(), initialTz) : ''))
  const [metric, setMetric] = useState<(typeof METRICS)[number]['key']>('pageviews')
  const [tab, setTab] = useState<'overview' | 'users'>('overview')
  const [selectedUser, setSelectedUser] = useState<string | null>(null)
  const [refreshKey, setRefreshKey] = useState(0)
  const [updated, setUpdated] = useState<Date | null>(initialOverview ? new Date() : null)
  const [skip, setSkip] = useState(false)

  useEffect(() => {
    const z = Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC'
    if (validTimeZone(z)) {
      document.cookie = `${TZ_COOKIE}=${encodeURIComponent(z)};path=/;max-age=31536000;samesite=lax`
      setTz((prev) => prev || z)
    } else {
      setTz((prev) => prev || 'UTC')
    }
    try { setSkip(localStorage.getItem('hk-no-track') === '1') } catch { /* storage blocked */ }
  }, [])

  useEffect(() => {
    if (!tz || cFrom) return
    setCFrom(ymdInZone(addDays(new Date(), -13), tz))
    setCTo(ymdInZone(new Date(), tz))
  }, [tz, cFrom])

  const range = useMemo(() => (tz ? rangeForPreset(preset, tz, cFrom, cTo) : null), [preset, tz, cFrom, cTo])
  const days = range ? Math.round((range.to.getTime() - range.from.getTime()) / 86_400_000) : 0
  const rangeError = preset === 'custom' && !range ? 'Start day must be on or before the end day.' : days > 400 ? 'Range can be at most 400 days.' : ''
  const qs = range && tz && !rangeError ? `from=${encodeURIComponent(range.from.toISOString())}&to=${encodeURIComponent(range.to.toISOString())}&tz=${encodeURIComponent(tz)}` : null
  const seeded = !!initialOverview && !!initialQs && qs === initialQs && refreshKey === 0
  const api = useApi<Overview>(qs && storeKind !== 'none' && !seeded ? `/api/analytics/overview?${qs}&r=${refreshKey}` : null)
  useEffect(() => { if (api.data) setUpdated(new Date()) }, [api.data])

  const o = api.data ?? (seeded ? initialOverview : null)
  const t = o?.totals
  const bucket: 'hour' | 'day' = range && range.to.getTime() - range.from.getTime() <= 2 * 86_400_000 + 3_600_000 ? 'hour' : 'day'
  const unit = bucket === 'hour' ? 'hour' : 'day'
  const metricDef = METRICS.find((m) => m.key === metric) ?? METRICS[0]
  const empty = !!t && t.pageviews === 0 && t.signed_in_users === 0 && t.errors === 0
  const pps = t && t.sessions > 0 ? t.pageviews / t.sessions : null
  const clickTotal = o?.clicks.reduce((s, x) => s + x.clicks, 0) ?? 0
  const rangeLabel = range && tz && !rangeError
    ? `${range.from.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', timeZone: tz })}${days > 1 ? ` – ${addDays(range.to, -1).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: tz })}` : ''}`
    : ''

  const visitorsSpark = seriesOf(o, 'visitors')
  const sessionsSpark = seriesOf(o, 'sessions')
  const viewsSpark = seriesOf(o, 'pageviews')
  const dlSpark = seriesOf(o, 'downloads')
  const coSpark = seriesOf(o, 'checkouts')
  const siSpark = seriesOf(o, 'signins')

  return (
    <div className="analytics-ui min-h-dvh bg-[#f3f3f0]">
      <header className="sticky top-0 z-40 border-b border-white/10 bg-[#131316]/95 text-white backdrop-blur-md">
        <div className={`${shell} flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-2 py-2`}>
          <div className="flex min-w-0 items-center gap-4">
            <Link href="/" className="flex min-w-0 cursor-pointer items-center gap-2.5 text-[15px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
              <span className="inline-grid size-8 shrink-0 place-items-center rounded-[28%] bg-white text-ink">
                <GhostMark className="w-[64%]" />
              </span>
              <span className="truncate">HeyKiki <span className="font-normal text-white/50">Analytics</span></span>
            </Link>
            <nav aria-label="Sections" className="flex cursor-pointer gap-0.5 rounded-lg bg-white/10 p-0.5 text-[13px] font-medium">
              {([
                { key: 'overview' as const, label: 'Overview' },
                { key: 'users' as const, label: 'Users' },
              ]).map((k) => (
                <button
                  key={k.key}
                  type="button"
                  aria-pressed={tab === k.key}
                  onClick={() => setTab(k.key)}
                  className={`${btn} !cursor-pointer h-8 rounded-md px-3.5 transition ${tab === k.key ? 'bg-white text-ink shadow-sm' : 'text-white/70 hover:bg-white/10 hover:text-white'}`}
                >
                  {k.label}
                </button>
              ))}
            </nav>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {tab === 'overview' && (
              <div role="group" aria-label="Date range" className="flex cursor-pointer gap-0.5 rounded-lg bg-white/10 p-0.5 text-[13px] font-medium">
                {PRESETS.map((p) => (
                  <button
                    key={p.key}
                    type="button"
                    aria-pressed={preset === p.key}
                    onClick={() => setPreset(p.key)}
                    className={`${btn} !cursor-pointer h-8 rounded-md px-3 transition ${preset === p.key ? 'bg-white text-ink shadow-sm' : 'text-white/70 hover:bg-white/10 hover:text-white'}`}
                  >
                    {p.label}
                  </button>
                ))}
              </div>
            )}
            {updated && tab === 'overview' && (
              <p className="hidden text-[12px] text-white/45 sm:block" aria-live="polite">
                {updated.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })}
              </p>
            )}
            {tab === 'overview' && (
              <button
                type="button"
                onClick={() => setRefreshKey((k) => k + 1)}
                disabled={api.loading}
                className={`${btn} inline-flex h-8 items-center gap-1.5 rounded-md bg-white/10 px-3 text-[13px] font-medium text-white transition hover:bg-white/15 disabled:opacity-60`}
              >
                <svg viewBox="0 0 20 20" className={`size-3.5 ${api.loading ? 'animate-spin' : ''}`} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M16 10a6 6 0 1 1-1.8-4.3M16 3.5v3h-3" /></svg>
                Refresh
              </button>
            )}
          </div>
        </div>
      </header>

      <main id="main" className={`${shell} py-6 pb-16`}>
        {storeKind === 'memory' && (
          <p className="mb-5 rounded-xl border border-[#e8c44a]/40 bg-[#fff8d9] px-4 py-3 text-[13.5px] text-ink">
            Development preview: events stay in memory and disappear when the server restarts. Production uses the live database.
          </p>
        )}

        {storeKind === 'none' ? (
          <ErrorBox title="Analytics storage isn’t set up yet">
            Run <code className="rounded bg-white px-1.5 py-0.5 font-mono text-[12.5px]">supabase/migrations/0002_analytics.sql</code> in the Supabase SQL editor, set <code className="rounded bg-white px-1.5 py-0.5 font-mono text-[12.5px]">SUPABASE_SECRET_KEY</code> in your hosting environment, then redeploy.
          </ErrorBox>
        ) : (
          <>
            <div className="mb-5 flex flex-wrap items-end justify-between gap-3">
              <div>
                <h1 className="text-[22px] font-semibold tracking-[-0.03em] text-ink">{tab === 'overview' ? 'Overview' : 'Signed-in users'}</h1>
                <p className="mt-1 text-[13px] text-ink-3" aria-live="polite">
                  {tab === 'overview' && rangeLabel ? `${rangeLabel} · ${tz}` : tab === 'users' ? 'People who signed in with Google, and what they did on the site' : ''}
                  {updated && tab === 'overview' && <span className="sm:hidden"> · Updated {updated.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })}</span>}
                </p>
              </div>
            </div>

            {tab === 'overview' && preset === 'custom' && (
              <div className="mb-5 flex flex-wrap items-center gap-3 rounded-xl border border-line bg-white px-4 py-3 text-[13.5px]">
                <label className="flex cursor-pointer items-center gap-2 text-ink-3">From <input type="date" value={cFrom} max={cTo || todayStr} onChange={(e) => setCFrom(e.target.value)} className="h-9 cursor-pointer rounded-lg border border-line bg-white px-3 text-ink outline-none focus:border-ink" /></label>
                <label className="flex cursor-pointer items-center gap-2 text-ink-3">To <input type="date" value={cTo} min={cFrom} max={todayStr} onChange={(e) => setCTo(e.target.value)} className="h-9 cursor-pointer rounded-lg border border-line bg-white px-3 text-ink outline-none focus:border-ink" /></label>
                {rangeError && <p role="alert" className="text-coral">{rangeError}</p>}
              </div>
            )}

            {tab === 'users' ? (
              <UsersPanel selected={selectedUser} onSelect={setSelectedUser} />
            ) : api.error === 'not_found' ? (
              <ErrorBox title="Your session ended">Sign in again and reload this page.</ErrorBox>
            ) : api.error === 'not_configured' ? (
              <ErrorBox title="Analytics storage isn’t set up yet">Run the SQL migration and set <code className="font-mono text-[12.5px]">SUPABASE_SECRET_KEY</code>, then redeploy.</ErrorBox>
            ) : api.error ? (
              <ErrorBox title="Couldn’t load the numbers" onRetry={api.reload}>The query failed. If you just ran the SQL migration, make sure it finished without errors.</ErrorBox>
            ) : (
              <div className="grid gap-5">
                <section aria-label="Traffic" className="grid grid-cols-2 gap-3 lg:grid-cols-5">
                  <Stat loading={!t} label="Visitors" value={fmtInt(t?.visitors)} sub={vsPrevious(visitorsSpark, unit) ?? 'Unique visitors per day'} accent="#2f7bf2" spark={visitorsSpark} />
                  <Stat loading={!t} label="Sessions" value={fmtInt(t?.sessions)} sub={vsPrevious(sessionsSpark, unit)} accent="#8d5cf0" spark={sessionsSpark} />
                  <Stat loading={!t} label="Page views" value={fmtInt(t?.pageviews)} sub={vsPrevious(viewsSpark, unit)} accent="#ff7d1f" spark={viewsSpark} />
                  <Stat loading={!t} label="Pages / session" value={pps === null ? '–' : pps.toFixed(1)} sub={t ? `${fmtInt(t.pageviews)} views · ${fmtInt(t.sessions)} sessions` : undefined} accent="#17b3a6" />
                  <Stat loading={!t} label="Avg time on page" value={fmtDuration(t?.avg_seconds)} sub="Until leave or tab switch" accent="#6b6b74" />
                </section>

                <section aria-label="Conversion" className="grid grid-cols-2 gap-3 lg:grid-cols-5">
                  <Stat loading={!t} label="Downloads" value={fmtInt(t?.downloads)} sub={t ? `${plural(t.download_sessions, 'session')} · ${fmtRate(t.download_sessions, t.sessions)} of sessions` : vsPrevious(dlSpark, unit)} accent="#1fb866" spark={dlSpark} />
                  <Stat loading={!t} label="Get Pro" value={fmtInt(t?.checkouts)} sub={t ? `${plural(t.checkout_sessions, 'session')} · ${fmtRate(t.checkout_sessions, t.sessions)} of sessions` : vsPrevious(coSpark, unit)} accent="#ff5c9d" spark={coSpark} />
                  <Stat loading={!t} label="Sign-ins" value={fmtInt(t?.signins)} sub={t ? `${fmtRate(t.signin_sessions, t.sessions)} of sessions` : vsPrevious(siSpark, unit)} accent="#17b3a6" spark={siSpark} />
                  <Stat loading={!t} label="Signed-in users" value={fmtInt(t?.signed_in_users)} sub="Google accounts in this range" accent="#8d5cf0" />
                  <Stat loading={!t} label="Errors" value={fmtInt(t?.errors)} sub="JavaScript errors on the site" accent="#ff5c5c" />
                </section>

                {empty && (
                  <Empty>
                    No visits recorded in this range yet. New visits appear a few seconds after someone opens the site. Visits are skipped for bots, people who send Do Not Track or Global Privacy Control, and your own signed-in visits.
                  </Empty>
                )}

                <Panel eyebrow title="Traffic over time"
                  hint={!o ? undefined : `${fmtInt(o.series.reduce((s, p) => s + p[metric], 0))} ${metricDef.label.toLowerCase()} in this range`}
                  action={
                    <div role="group" aria-label="Chart metric" className="flex max-w-full flex-wrap justify-end gap-0.5 rounded-lg bg-wash p-0.5">
                      {METRICS.map((m) => (
                        <button
                          key={m.key}
                          type="button"
                          aria-pressed={metric === m.key}
                          onClick={() => setMetric(m.key)}
                          className={`${btn} !cursor-pointer h-8 rounded-md px-2.5 text-[12.5px] font-medium transition ${metric === m.key ? 'bg-white text-ink shadow-sm' : 'text-ink-2 hover:text-ink'}`}
                        >
                          {m.label}
                        </button>
                      ))}
                    </div>
                  }
                >
                  {!o ? <div className="h-[288px] animate-pulse rounded-xl bg-wash" aria-hidden="true" /> : (
                    <TimeChart points={o.series.map((s) => ({ t: s.t, v: s[metric] }))} bucket={bucket} label={metricDef.label} color={metricDef.color} />
                  )}
                </Panel>

                <div className="grid gap-5 lg:grid-cols-[minmax(0,0.95fr)_minmax(0,1.05fr)]">
                  <Panel eyebrow title="Conversion funnel" hint="Each step is counted on its own, not as a strict sequence. Percent is of all visits; drop is from the previous row.">
                    {!o ? <Skeleton rows={5} /> : <Funnel steps={o.funnel} />}
                  </Panel>
                  <Panel eyebrow title="Top pages">
                    {!o ? <Skeleton /> : o.pages.length === 0 ? <Empty /> : (
                      <Table caption="Top pages" head={[{ label: 'Page' }, { label: 'Views', right: true }, { label: 'Share', right: true }, { label: 'Sessions', right: true }, { label: 'Avg time', right: true }]}>
                        {o.pages.map((p) => (
                          <tr key={p.path}>
                            <Td className="max-w-[220px] truncate font-mono text-[12.5px]">{p.path}</Td>
                            <Td right mono>{fmtInt(p.views)}</Td>
                            <Td right mono className="text-ink-3">{t ? fmtRate(p.views, t.pageviews) : '–'}</Td>
                            <Td right mono>{fmtInt(p.sessions)}</Td>
                            <Td right mono>{fmtDuration(p.avg_seconds)}</Td>
                          </tr>
                        ))}
                      </Table>
                    )}
                  </Panel>
                </div>

                <div className="grid gap-5 lg:grid-cols-2">
                  <Panel eyebrow title="Acquisition" hint="First source of each session: UTM source, otherwise the referring site">
                    {!o ? <Skeleton /> : <BarList shareOf={t?.sessions} empty="No sources in this range." rows={o.sources.map((s) => ({ key: s.label, label: s.label === '(direct)' ? 'Direct / none' : s.label, value: s.count }))} />}
                    {o && o.campaigns.length > 0 && (
                      <div className="mt-5">
                        <p className="mb-2 text-[11.5px] font-semibold uppercase tracking-[0.06em] text-ink-3">Campaigns</p>
                        <Table caption="Campaigns" head={[{ label: 'Source' }, { label: 'Medium' }, { label: 'Campaign' }, { label: 'Sessions', right: true }, { label: 'Share', right: true }]}>
                          {o.campaigns.map((c) => (
                            <tr key={`${c.source}|${c.medium}|${c.campaign}`}>
                              <Td>{c.source || '–'}</Td>
                              <Td>{c.medium || '–'}</Td>
                              <Td>{c.campaign || '–'}</Td>
                              <Td right mono>{fmtInt(c.sessions)}</Td>
                              <Td right mono className="text-ink-3">{t ? fmtRate(c.sessions, t.sessions) : '–'}</Td>
                            </tr>
                          ))}
                        </Table>
                      </div>
                    )}
                  </Panel>
                  <Panel eyebrow title="Geography" hint="Country from the hosting provider’s header. The address itself is never stored.">
                    {!o ? <Skeleton /> : <BarList shareOf={t?.sessions} empty="No country data (it only exists on the live site)." rows={o.countries.map((c) => ({ key: c.label, label: <>{flag(c.label === 'unknown' ? null : c.label)} {country(c.label)}</>, value: c.count }))} />}
                  </Panel>
                </div>

                <div className="grid gap-5 md:grid-cols-3">
                  <Panel eyebrow title="Devices">{!o ? <Skeleton rows={3} /> : <BarList color="bg-sky/20" shareOf={t?.sessions} rows={o.devices.map((d) => ({ key: d.label, label: title(d.label), value: d.count }))} />}</Panel>
                  <Panel eyebrow title="Browsers">{!o ? <Skeleton rows={3} /> : <BarList color="bg-sky/20" shareOf={t?.sessions} rows={o.browsers.map((d) => ({ key: d.label, label: title(d.label), value: d.count }))} />}</Panel>
                  <Panel eyebrow title="Operating systems">{!o ? <Skeleton rows={3} /> : <BarList color="bg-sky/20" shareOf={t?.sessions} rows={o.systems.map((d) => ({ key: d.label, label: title(d.label), value: d.count }))} />}</Panel>
                </div>

                <Panel eyebrow title="Clicks" hint="Every tracked button and link, by its fixed name (not the visible text).">
                  {!o ? <Skeleton /> : o.clicks.length === 0 ? <Empty /> : (
                    <Table caption="Tracked clicks" head={[{ label: 'Element' }, { label: 'Kind' }, { label: 'Clicks', right: true }, { label: 'Share', right: true }, { label: 'Sessions', right: true }]}>
                      {o.clicks.map((c) => {
                        const l = clickLabel(c.name)
                        return (
                          <tr key={c.name}>
                            <Td>
                              <span className="font-medium text-ink">{l.kind === 'account' ? title(l.label) : `${title(l.group)} · ${title(l.label)}`}</span>
                              <span className="ml-1.5 font-mono text-[11.5px] text-ink-3">{c.name}</span>
                            </Td>
                            <Td><Pill tone={l.kind === 'download' ? 'leaf' : l.kind === 'checkout' ? 'sun' : l.kind === 'account' || l.kind === 'signin' || l.kind === 'signout' ? 'grape' : 'wash'}>{title(l.group)}</Pill></Td>
                            <Td right mono>{fmtInt(c.clicks)}</Td>
                            <Td right mono className="text-ink-3">{fmtRate(c.clicks, clickTotal)}</Td>
                            <Td right mono>{fmtInt(c.sessions)}</Td>
                          </tr>
                        )
                      })}
                    </Table>
                  )}
                </Panel>

                <div className="grid gap-5 lg:grid-cols-2">
                  <Panel eyebrow title="Scroll depth" hint="How far people scrolled on pages long enough to scroll. Counts of page views that reached each point.">
                    {!o ? <Skeleton rows={4} /> : <BarList color="bg-teal/25" shareOf={t?.pageviews} empty="No scroll data yet." rows={o.scroll.map((s) => ({ key: s.label, label: `${s.label}%`, value: s.count }))} />}
                  </Panel>
                  <Panel eyebrow title="Browser errors" hint="JavaScript errors visitors hit (up to 5 per page load). Email addresses and query strings are removed.">
                    {!o ? <Skeleton rows={3} /> : o.errors.length === 0 ? <Empty>No errors in this range.</Empty> : (
                      <Table caption="Browser errors" head={[{ label: 'Message' }, { label: 'Page' }, { label: 'Count', right: true }, { label: 'Last seen', right: true }]}>
                        {o.errors.map((e) => (
                          <tr key={`${e.name}|${e.detail}|${e.path}`}>
                            <Td className="max-w-[280px] break-words">{e.detail || e.name}</Td>
                            <Td className="font-mono text-[12.5px]">{e.path || '–'}</Td>
                            <Td right mono>{fmtInt(e.count)}</Td>
                            <Td right className="whitespace-nowrap text-ink-3">{new Date(e.last_seen).toLocaleString('en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}</Td>
                          </tr>
                        ))}
                      </Table>
                    )}
                  </Panel>
                </div>

                <Panel eyebrow title="Live activity" hint="Newest first. Click a signed-in person to open their timeline.">
                  {qs && <ActivityFeed range={qs} refreshKey={refreshKey} onUser={(id) => { setSelectedUser(id); setTab('users') }} />}
                </Panel>
              </div>
            )}

            <footer className="mt-10 flex flex-wrap items-center justify-between gap-3 border-t border-line pt-5 text-[12.5px] text-ink-3">
              <label className="flex cursor-pointer items-center gap-2">
                <input
                  type="checkbox" checked={skip} className="size-4 accent-[#131316]"
                  onChange={(e) => { setSkip(e.target.checked); try { e.target.checked ? localStorage.setItem('hk-no-track', '1') : localStorage.removeItem('hk-no-track') } catch { /* storage blocked */ } }}
                />
                Don’t count visits from this browser (when you’re signed out)
              </label>
              <Link href="/" className="cursor-pointer rounded underline decoration-line underline-offset-4 hover:text-ink">heykiki.lol</Link>
            </footer>
          </>
        )}
      </main>
    </div>
  )
}

function title(s: string): string {
  if (!s) return s
  return s.replace(/[-_]/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase())
}

function Funnel({ steps }: { steps: Overview['funnel'] }) {
  const base = steps[0]?.sessions ?? 0
  if (base === 0) return <Empty>No visits yet.</Empty>
  return (
    <ol className="grid gap-4">
      {steps.map((s, i) => {
        const prev = i === 0 ? s.sessions : steps[i - 1].sessions
        const ofAll = base > 0 ? Math.min(s.sessions / base, 1) : 0
        const drop = i === 0 ? 0 : Math.max(prev - s.sessions, 0)
        return (
          <li key={s.key}>
            <div className="mb-1.5 flex items-baseline justify-between gap-3 text-[13.5px]">
              <span className="min-w-0 text-ink">
                <span className="mr-2 font-mono text-[11.5px] text-ink-3">{String(i + 1).padStart(2, '0')}</span>
                {FUNNEL_LABEL[s.key] ?? s.label}
              </span>
              <span className="shrink-0 font-mono tabular-nums text-ink-2">
                {fmtInt(s.sessions)}
                <span className="ml-2 text-ink-3">{i === 0 ? '100%' : fmtRate(s.sessions, base)}</span>
              </span>
            </div>
            <div className="h-2 overflow-hidden rounded-full bg-wash" aria-hidden="true">
              <div className="h-full rounded-full bg-gradient-to-r from-[#ff9a2e] to-[#ff5c5c]" style={{ width: `${Math.max(ofAll * 100, s.sessions > 0 ? 2 : 0)}%` }} />
            </div>
            {i > 0 && (
              <p className="mt-1 text-[11.5px] text-ink-3">
                {fmtRate(s.sessions, prev)} of previous step
                {drop > 0 ? ` · ${fmtInt(drop)} dropped` : ''}
              </p>
            )}
          </li>
        )
      })}
    </ol>
  )
}
