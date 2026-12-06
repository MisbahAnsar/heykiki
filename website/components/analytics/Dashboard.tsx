'use client'

import { useEffect, useMemo, useState } from 'react'
import Link from 'next/link'
import { GhostTile } from '../GhostMark'
import { clickLabel, flag, fmtDuration, fmtInt, fmtRate, plural } from '@/lib/analytics/format'
import { rangeForPreset, TZ_COOKIE, validTimeZone, ymdInZone, type RangePreset } from '@/lib/analytics/range'
import type { Overview } from '@/lib/analytics/types'
import { ActivityFeed } from './ActivityFeed'
import { TimeChart } from './TimeChart'
import { UsersPanel } from './UsersPanel'
import { useApi } from './useApi'
import { BarList, Empty, ErrorBox, Panel, Pill, Skeleton, Stat, Table, Td } from './ui'

type Preset = RangePreset
const PRESETS: { key: Preset; label: string }[] = [{ key: 'today', label: 'today' }, { key: '7d', label: '7 days' }, { key: '30d', label: '30 days' }, { key: 'custom', label: 'custom' }]
const btn = 'cursor-pointer disabled:cursor-not-allowed'
const METRICS = [
  { key: 'pageviews', label: 'Page views', color: '#ff7d1f' },
  { key: 'visitors', label: 'Visitors', color: '#2f7bf2' },
  { key: 'sessions', label: 'Sessions', color: '#8d5cf0' },
  { key: 'downloads', label: 'Download clicks', color: '#1fb866' },
  { key: 'checkouts', label: 'Get-pro clicks', color: '#ff5c9d' },
  { key: 'signins', label: 'Sign-ins', color: '#17b3a6' },
] as const

const addDays = (d: Date, n: number) => new Date(d.getTime() + n * 86_400_000)

const regionNames = typeof Intl !== 'undefined' && 'DisplayNames' in Intl ? new Intl.DisplayNames(['en'], { type: 'region' }) : null
const country = (c: string) => (c === 'unknown' ? 'unknown' : (() => { try { return regionNames?.of(c) ?? c } catch { return c } })())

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
  const rangeError = preset === 'custom' && !range ? 'pick a start day that is not after the end day.' : days > 400 ? 'the range can be at most 400 days.' : ''
  const qs = range && tz && !rangeError ? `from=${encodeURIComponent(range.from.toISOString())}&to=${encodeURIComponent(range.to.toISOString())}&tz=${encodeURIComponent(tz)}` : null
  const seeded = !!initialOverview && !!initialQs && qs === initialQs && refreshKey === 0
  const api = useApi<Overview>(qs && storeKind !== 'none' && !seeded ? `/api/analytics/overview?${qs}&r=${refreshKey}` : null)
  useEffect(() => { if (api.data) setUpdated(new Date()) }, [api.data])

  const o = api.data ?? (seeded ? initialOverview : null)
  const t = o?.totals
  const bucket: 'hour' | 'day' = range && range.to.getTime() - range.from.getTime() <= 2 * 86_400_000 + 3_600_000 ? 'hour' : 'day'
  const metricDef = METRICS.find((m) => m.key === metric) ?? METRICS[0]
  const empty = !!t && t.pageviews === 0 && t.signed_in_users === 0 && t.errors === 0

  return (
    <div className="analytics-ui min-h-dvh bg-[#fbfbf9]">
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center justify-between gap-3">
          <Link href="/" className="flex min-w-0 cursor-pointer items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
            <GhostTile className="size-8" />heykiki <span className="hidden font-normal text-ink-3 min-[420px]:inline">analytics</span>
          </Link>
          <nav aria-label="Sections" className="flex cursor-pointer gap-1 rounded-full bg-wash p-1 text-[13.5px] font-medium">
            {(['overview', 'users'] as const).map((k) => (
              <button key={k} type="button" aria-pressed={tab === k} onClick={() => setTab(k)} className={`${btn} !cursor-pointer h-8 rounded-full px-4 transition ${tab === k ? 'bg-white text-ink shadow-[0_1px_2px_rgb(0_0_0/0.08)]' : 'text-ink-3 hover:bg-white/70 hover:text-ink'}`}>{k}</button>
            ))}
          </nav>
        </div>
      </header>

      <main id="main" className="wrap py-6 pb-16 sm:py-8">
        {storeKind === 'memory' && <p className="mb-5 rounded-2xl bg-butter/20 px-4 py-3 text-[13.5px] text-ink">development preview: events are kept in memory only and disappear when the dev server restarts. the real database is not connected.</p>}

        {storeKind === 'none' ? (
          <ErrorBox title="analytics storage isn’t set up yet">
            run <code className="rounded bg-white px-1.5 py-0.5 font-mono text-[12.5px]">supabase/migrations/0002_analytics.sql</code> in the Supabase SQL editor, set <code className="rounded bg-white px-1.5 py-0.5 font-mono text-[12.5px]">SUPABASE_SECRET_KEY</code> in your hosting environment, then redeploy.
          </ErrorBox>
        ) : (
          <>
            <div className="flex flex-wrap items-end justify-between gap-4">
              <div>
                <h1 className="text-[clamp(28px,4vw,40px)] font-medium leading-[1.05] tracking-[-0.04em]">{tab === 'overview' ? 'overview' : 'users'}</h1>
                <p className="mt-1.5 text-[13.5px] text-ink-3" aria-live="polite">
                  {tab === 'overview' && range && tz && !rangeError ? `${range.from.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', timeZone: tz })}${days > 1 ? ` – ${addDays(range.to, -1).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: tz })}` : ''} · times in ${tz}` : tab === 'users' ? 'people who signed in with google, and what they did' : ''}
                  {updated && tab === 'overview' && <> · updated {updated.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })}</>}
                </p>
              </div>
              {tab === 'overview' && (
                <div className="flex flex-wrap items-center gap-2">
                  <div role="group" aria-label="Date range" className="flex cursor-pointer gap-1 rounded-full bg-wash p-1 text-[13.5px] font-medium">
                    {PRESETS.map((p) => (
                      <button key={p.key} type="button" aria-pressed={preset === p.key} onClick={() => setPreset(p.key)} className={`${btn} !cursor-pointer h-8 rounded-full px-3.5 transition ${preset === p.key ? 'bg-white text-ink shadow-[0_1px_2px_rgb(0_0_0/0.08)]' : 'text-ink-3 hover:bg-white/70 hover:text-ink'}`}>{p.label}</button>
                    ))}
                  </div>
                  <button type="button" onClick={() => setRefreshKey((k) => k + 1)} disabled={api.loading} className={`${btn} inline-flex h-10 items-center gap-2 rounded-full bg-ink px-4 text-[13.5px] font-medium text-white transition hover:bg-black disabled:opacity-60`}>
                    <svg viewBox="0 0 20 20" className={`size-4 ${api.loading ? 'animate-spin' : ''}`} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M16 10a6 6 0 1 1-1.8-4.3M16 3.5v3h-3" /></svg>
                    refresh
                  </button>
                </div>
              )}
            </div>

            {tab === 'overview' && preset === 'custom' && (
              <div className="mt-4 flex flex-wrap items-center gap-3 text-[13.5px]">
                <label className="flex cursor-pointer items-center gap-2 text-ink-3">from <input type="date" value={cFrom} max={cTo || todayStr} onChange={(e) => setCFrom(e.target.value)} className="h-10 cursor-pointer rounded-full border border-line bg-white px-3.5 text-ink outline-none focus:border-ink" /></label>
                <label className="flex cursor-pointer items-center gap-2 text-ink-3">to <input type="date" value={cTo} min={cFrom} max={todayStr} onChange={(e) => setCTo(e.target.value)} className="h-10 cursor-pointer rounded-full border border-line bg-white px-3.5 text-ink outline-none focus:border-ink" /></label>
                {rangeError && <p role="alert" className="text-coral">{rangeError}</p>}
              </div>
            )}

            {tab === 'users' ? (
              <div className="mt-6"><UsersPanel selected={selectedUser} onSelect={setSelectedUser} /></div>
            ) : api.error === 'not_found' ? (
              <div className="mt-6"><ErrorBox title="your session ended">sign in again and reload this page.</ErrorBox></div>
            ) : api.error === 'not_configured' ? (
              <div className="mt-6"><ErrorBox title="analytics storage isn’t set up yet">run the SQL migration and set <code className="font-mono text-[12.5px]">SUPABASE_SECRET_KEY</code>, then redeploy.</ErrorBox></div>
            ) : api.error ? (
              <div className="mt-6"><ErrorBox title="couldn’t load the numbers" onRetry={api.reload}>the query failed. if you just ran the SQL migration, make sure it finished without errors.</ErrorBox></div>
            ) : (
              <div className="mt-6 grid gap-5">
                <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-5">
                  <Stat loading={!t} label="visitors" value={fmtInt(t?.visitors)} sub="unique per day" />
                  <Stat loading={!t} label="sessions" value={fmtInt(t?.sessions)} />
                  <Stat loading={!t} label="page views" value={fmtInt(t?.pageviews)} />
                  <Stat loading={!t} label="signed-in users" value={fmtInt(t?.signed_in_users)} />
                  <Stat loading={!t} label="avg time on page" value={fmtDuration(t?.avg_seconds)} sub="until they leave or switch tabs" />
                  <Stat loading={!t} label="download clicks" value={fmtInt(t?.downloads)} sub={t ? plural(t.download_sessions, 'session') : undefined} />
                  <Stat loading={!t} label="get-pro clicks" value={fmtInt(t?.checkouts)} sub={t ? plural(t.checkout_sessions, 'session') : undefined} />
                  <Stat loading={!t} label="download rate" value={t ? fmtRate(t.download_sessions, t.sessions) : '–'} sub="sessions that clicked download" />
                  <Stat loading={!t} label="get-pro rate" value={t ? fmtRate(t.checkout_sessions, t.sessions) : '–'} sub="sessions that clicked get pro" />
                  <Stat loading={!t} label="sign-in rate" value={t ? fmtRate(t.signin_sessions, t.sessions) : '–'} sub={t ? plural(t.signins, 'sign-in') : undefined} />
                </div>

                {empty && (
                  <Empty>
                    no visits recorded in this range yet. new visits appear a few seconds after someone opens the site. visits are skipped for bots, people who send do-not-track or global-privacy-control, and your own signed-in visits.
                  </Empty>
                )}

                <Panel
                  title="traffic"
                  action={
                    <div role="group" aria-label="Chart metric" className="flex max-w-full flex-wrap justify-end gap-1">
                      {METRICS.map((m) => (
                        <button key={m.key} type="button" aria-pressed={metric === m.key} onClick={() => setMetric(m.key)} className={`${btn} !cursor-pointer h-8 rounded-full px-3 text-[12.5px] font-medium transition ${metric === m.key ? 'bg-ink text-white' : 'bg-wash text-ink-2 hover:bg-[#ededea]'}`}>{m.label.toLowerCase()}</button>
                      ))}
                    </div>
                  }
                >
                  {!o ? <div className="h-[240px] animate-pulse rounded-2xl bg-wash" aria-hidden="true" /> : (
                    <TimeChart points={o.series.map((s) => ({ t: s.t, v: s[metric] }))} bucket={bucket} label={metricDef.label} color={metricDef.color} />
                  )}
                </Panel>

                <div className="grid gap-5 lg:grid-cols-2">
                  <Panel title="funnel" hint="of all visits, how many reached each step (each step is counted on its own, not one after another)">
                    {!o ? <Skeleton rows={5} /> : <Funnel steps={o.funnel} />}
                  </Panel>
                  <Panel title="top pages">
                    {!o ? <Skeleton /> : o.pages.length === 0 ? <Empty /> : (
                      <Table caption="Top pages" head={[{ label: 'page' }, { label: 'views', right: true }, { label: 'sessions', right: true }, { label: 'avg time', right: true }]}>
                        {o.pages.map((p) => (
                          <tr key={p.path}><Td className="max-w-[200px] truncate font-mono text-[12.5px]">{p.path}</Td><Td right mono>{fmtInt(p.views)}</Td><Td right mono>{fmtInt(p.sessions)}</Td><Td right mono>{fmtDuration(p.avg_seconds)}</Td></tr>
                        ))}
                      </Table>
                    )}
                  </Panel>
                </div>

                <div className="grid gap-5 lg:grid-cols-2">
                  <Panel title="where visitors come from" hint="first source of each session: utm source, else the referring site">
                    {!o ? <Skeleton /> : <BarList rows={o.sources.map((s) => ({ key: s.label, label: s.label, value: s.count }))} />}
                    {o && o.campaigns.length > 0 && (
                      <div className="mt-5">
                        <Table caption="Campaigns" head={[{ label: 'source' }, { label: 'medium' }, { label: 'campaign' }, { label: 'sessions', right: true }]}>
                          {o.campaigns.map((c) => <tr key={`${c.source}|${c.medium}|${c.campaign}`}><Td>{c.source || '–'}</Td><Td>{c.medium || '–'}</Td><Td>{c.campaign || '–'}</Td><Td right mono>{fmtInt(c.sessions)}</Td></tr>)}
                        </Table>
                      </div>
                    )}
                  </Panel>
                  <Panel title="countries" hint="from the hosting provider’s country header; the address itself is never stored">
                    {!o ? <Skeleton /> : <BarList empty="no country data (it only exists on the live site)." rows={o.countries.map((c) => ({ key: c.label, label: <>{flag(c.label === 'unknown' ? null : c.label)} {country(c.label)}</>, value: c.count }))} />}
                  </Panel>
                </div>

                <div className="grid gap-5 md:grid-cols-3">
                  <Panel title="devices">{!o ? <Skeleton rows={3} /> : <BarList color="bg-sky/20" rows={o.devices.map((d) => ({ key: d.label, label: d.label, value: d.count }))} />}</Panel>
                  <Panel title="browsers">{!o ? <Skeleton rows={3} /> : <BarList color="bg-sky/20" rows={o.browsers.map((d) => ({ key: d.label, label: d.label, value: d.count }))} />}</Panel>
                  <Panel title="operating systems">{!o ? <Skeleton rows={3} /> : <BarList color="bg-sky/20" rows={o.systems.map((d) => ({ key: d.label, label: d.label, value: d.count }))} />}</Panel>
                </div>

                <Panel title="clicks" hint="every tracked button and link, by its fixed name (not its text)">
                  {!o ? <Skeleton /> : o.clicks.length === 0 ? <Empty /> : (
                    <Table caption="Tracked clicks" head={[{ label: 'element' }, { label: 'kind' }, { label: 'clicks', right: true }, { label: 'sessions', right: true }]}>
                      {o.clicks.map((c) => {
                        const l = clickLabel(c.name)
                        return (
                          <tr key={c.name}>
                            <Td><span className="font-medium text-ink">{l.kind === 'account' ? l.label : `${l.group} · ${l.label}`}</span> <span className="ml-1 font-mono text-[11.5px] text-ink-3">{c.name}</span></Td>
                            <Td><Pill tone={l.kind === 'download' ? 'leaf' : l.kind === 'checkout' ? 'sun' : l.kind === 'account' || l.kind === 'signin' || l.kind === 'signout' ? 'grape' : 'wash'}>{l.group}</Pill></Td>
                            <Td right mono>{fmtInt(c.clicks)}</Td><Td right mono>{fmtInt(c.sessions)}</Td>
                          </tr>
                        )
                      })}
                    </Table>
                  )}
                </Panel>

                <div className="grid gap-5 lg:grid-cols-2">
                  <Panel title="scroll depth" hint="how far people scrolled on pages long enough to scroll (counts of page views that reached each point)">
                    {!o ? <Skeleton rows={4} /> : <BarList color="bg-teal/25" empty="no scroll data yet." rows={o.scroll.map((s) => ({ key: s.label, label: `${s.label}%`, value: s.count }))} />}
                  </Panel>
                  <Panel title="browser errors" hint="javascript errors visitors hit (up to 5 per page load; e-mail addresses and query strings are removed)">
                    {!o ? <Skeleton rows={3} /> : o.errors.length === 0 ? <Empty>no errors in this range. nice.</Empty> : (
                      <Table caption="Browser errors" head={[{ label: 'message' }, { label: 'page' }, { label: 'count', right: true }]}>
                        {o.errors.map((e) => <tr key={`${e.name}|${e.detail}|${e.path}`}><Td className="max-w-[260px] break-words">{e.detail || e.name}</Td><Td className="font-mono text-[12.5px]">{e.path || '–'}</Td><Td right mono>{fmtInt(e.count)}</Td></tr>)}
                      </Table>
                    )}
                  </Panel>
                </div>

                <Panel title="recent activity" hint="newest first. click a signed-in person to see their whole timeline.">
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
                don’t count visits from this browser (when you’re signed out)
              </label>
              <Link href="/" className="cursor-pointer rounded underline decoration-line underline-offset-4 hover:text-ink">heykiki.lol</Link>
            </footer>
          </>
        )}
      </main>
    </div>
  )
}

function Funnel({ steps }: { steps: Overview['funnel'] }) {
  const base = steps[0]?.sessions ?? 0
  if (base === 0) return <Empty>no visits yet.</Empty>
  return (
    <ol className="grid gap-3">
      {steps.map((s, i) => {
        const pct = Math.min(s.sessions / base, 1)
        return (
          <li key={s.key}>
            <div className="mb-1 flex items-baseline justify-between gap-3 text-[13.5px]">
              <span className="text-ink"><span className="mr-2 font-mono text-[12px] text-ink-3">{i + 1}</span>{s.label}</span>
              <span className="font-mono tabular-nums text-ink-2">{fmtInt(s.sessions)}<span className="ml-2 text-ink-3">{i === 0 ? '' : fmtRate(s.sessions, base)}</span></span>
            </div>
            <div className="h-2.5 overflow-hidden rounded-full bg-wash" aria-hidden="true"><div className="h-full rounded-full bg-gradient-to-r from-[#ff9a2e] to-[#ff5c5c]" style={{ width: `${Math.max(pct * 100, s.sessions > 0 ? 2 : 0)}%` }} /></div>
          </li>
        )
      })}
    </ol>
  )
}

