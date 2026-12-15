import type { ReactNode } from 'react'
import Link from 'next/link'
import { SignOutButton } from '@/components/SignOut'
import { AppShell } from '@/components/app/chrome'
import { AppleLogo, IconCheck, IconLock } from '@/components/Icons'
import { BarList, Empty } from '@/components/analytics/ui'
import { describe, flag, fmtAgo, fmtInt } from '@/lib/analytics/format'
import type { ActivityRow } from '@/lib/analytics/types'
import type { AccountView } from '@/lib/account/data'
import { PRO_MACS } from '@/lib/account/stats'
import { DEFAULT_LIMITS } from '@/lib/limits'
import { DownloadNote } from '@/components/DownloadNote'
import {
  BASIC_CHECKOUT_URL,
  BASIC_PRICE,
  CONTACT_EMAIL,
  DOWNLOAD_URL,
  PRO_CHECKOUT_URL,
  PRO_PRICE,
} from '@/lib/site'

const shell = 'mx-auto w-full max-w-[920px]'
const card = 'rounded-xl border border-[#e6e6e2] bg-white'

const regionNames = typeof Intl !== 'undefined' && 'DisplayNames' in Intl ? new Intl.DisplayNames(['en'], { type: 'region' }) : null
function countryName(code: string): string {
  if (code === 'unknown') return 'Unknown'
  try { return regionNames?.of(code) ?? code } catch { return code }
}

function absWhen(iso: string): string {
  return new Date(iso).toLocaleString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })
}

function memberDate(iso: string | null): string {
  if (!iso) return '—'
  return new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
}

function relative(iso: string | null): { label: string; title: string } {
  if (!iso) return { label: '—', title: '' }
  const abs = absWhen(iso)
  return { label: fmtAgo(iso) || abs, title: abs }
}

function activityLine(e: { type: string; name: string | null; path: string | null }): string {
  const text = describe({ type: e.type, name: e.name, path: e.path, detail: null, value: null } as Pick<ActivityRow, 'type' | 'name' | 'path' | 'detail' | 'value'>)
  return text || e.type
}

function initials(name: string, email: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean)
  if (parts.length >= 2) return `${parts[0]![0] ?? ''}${parts[1]![0] ?? ''}`.toUpperCase()
  if (parts[0] && parts[0].length >= 2) return parts[0].slice(0, 2).toUpperCase()
  const ch = (email.trim()[0] ?? 'K')
  return ch.toUpperCase()
}

function Panel({ title, hint, children, id }: { title: string; hint?: string; children: ReactNode; id?: string }) {
  return (
    <section id={id} className={`${card} scroll-mt-6 p-5`}>
      <h2 className="text-[15px] font-medium tracking-[-0.01em] text-ink">{title}</h2>
      {hint && <p className="mt-1 text-[13.5px] leading-[1.5] text-ink-3">{hint}</p>}
      <div className={hint ? 'mt-4' : 'mt-3'}>{children}</div>
    </section>
  )
}

function Spark({ series }: { series: { day: string; views: number }[] }) {
  const max = Math.max(...series.map((s) => s.views), 1)
  const track = 72
  return (
    <div className="flex h-[72px] items-end gap-px" role="img" aria-label="Page views over the last 30 days">
      {series.map((s) => {
        const px = s.views === 0 ? 2 : Math.max(6, Math.round((s.views / max) * track))
        return (
          <div key={s.day} className="group relative flex h-full min-w-0 flex-1 items-end" title={`${s.day}: ${s.views}`}>
            <span className="pointer-events-none absolute bottom-full left-1/2 z-10 mb-1 hidden -translate-x-1/2 whitespace-nowrap rounded bg-ink px-1.5 py-0.5 text-[11px] text-white group-hover:block">
              {s.day.slice(5)} · {s.views}
            </span>
            <div className={`w-full ${s.views ? 'bg-ink/80' : 'bg-[#eee]'}`} style={{ height: px }} />
          </div>
        )
      })}
    </div>
  )
}

function Metric({ label, value, sub }: { label: string; value: string; sub: string }) {
  return (
    <div className="px-5 py-4">
      <p className="text-[12.5px] text-ink-3">{label}</p>
      <p className="mt-1 text-[22px] font-medium leading-none tracking-[-0.03em] text-ink tabular-nums">{value}</p>
      <p className="mt-1.5 text-[12.5px] leading-[1.4] text-ink-3">{sub}</p>
    </div>
  )
}

export function AccountDashboard({ account }: { account: AccountView }) {
  const pro = account.plan === 'pro'
  const site = account.site
  const included = account.features.filter((f) => f.free || pro)
  const locked = account.features.filter((f) => !f.free && !pro)
  const lastSignIn = relative(account.lastSignIn)
  const lastSeen = relative(account.lastSeen)
  const lastVisit = relative(site?.lastVisit ?? null)
  const voiceDay = fmtInt(DEFAULT_LIMITS.pro.voice.day)
  const voiceMonth = fmtInt(DEFAULT_LIMITS.pro.voice.month)
  const emptySite = !account.siteLoaded || !site || site.pageviews === 0

  return (
    <AppShell
      plain
      product="Account"
      nav={[
        { id: 'profile', label: 'Profile', href: '#profile', active: true },
        { id: 'plan', label: 'Plan', href: '#plan' },
        { id: 'mac', label: 'Mac app', href: '#mac' },
        ...(account.isOwner ? [{ id: 'activity', label: 'Activity', href: '#activity' }] : []),
        ...(account.isOwner ? [{ id: 'admin', label: 'Admin', href: '/admin' }] : []),
      ]}
      tools={
        <SignOutButton track="signout:account" className="inline-flex h-8 items-center rounded-lg border border-[#ddd] bg-white px-3 text-[13px] font-medium text-ink transition hover:bg-wash" />
      }
      footer={
        <div className="grid gap-3">
          <div className="grid gap-2">
            <Link href="/" className="text-white/70 hover:text-white">heykiki.lol</Link>
            <a href={`mailto:${CONTACT_EMAIL}`} className="text-white/70 hover:text-white">{CONTACT_EMAIL}</a>
          </div>
          <SignOutButton track="signout:account" className="text-left text-[13px] font-medium text-white/80 hover:text-white" />
        </div>
      }
    >
      <main id="main" className={`${shell} pb-12`}>
        <section id="profile" className={`${card} scroll-mt-6 px-5 py-5 sm:px-6`}>
          <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div className="flex min-w-0 items-center gap-3.5">
              {account.avatar ? (
                /* eslint-disable-next-line @next/next/no-img-element */
                <img src={account.avatar} alt="" referrerPolicy="no-referrer" className="size-11 rounded-full border border-[#e6e6e2] object-cover" />
              ) : (
                <span className="inline-grid size-11 place-items-center rounded-full bg-ink text-[13px] font-medium text-white" aria-hidden="true">
                  {initials(account.name, account.email)}
                </span>
              )}
              <div className="min-w-0">
                <h1 className="truncate text-[20px] font-medium leading-tight tracking-[-0.02em] text-ink">
                  {account.name || 'Your account'}
                </h1>
                <p className="mt-0.5 truncate text-[14px] text-ink-2">{account.email || 'Signed in'}</p>
              </div>
            </div>
            <div className="flex items-center gap-3">
              <p className="text-[13px] text-ink-3">{pro ? 'Pro' : 'No Mac license'} · Google</p>
              <SignOutButton track="signout:account" className="inline-flex h-8 items-center rounded-lg border border-[#ddd] bg-white px-3 text-[13px] font-medium text-ink transition hover:bg-wash" />
            </div>
          </div>
          <dl className="mt-5 grid gap-4 border-t border-[#eee] pt-4 sm:grid-cols-3">
            <div>
              <dt className="text-[12.5px] text-ink-3">Member since</dt>
              <dd className="mt-0.5 text-[14px] text-ink">{memberDate(account.memberSince)}</dd>
            </div>
            <div>
              <dt className="text-[12.5px] text-ink-3">Last sign-in</dt>
              <dd className="mt-0.5 text-[14px] text-ink" title={lastSignIn.title}>{lastSignIn.label}</dd>
            </div>
            <div>
              <dt className="text-[12.5px] text-ink-3">Last seen here</dt>
              <dd className="mt-0.5 text-[14px] text-ink" title={lastSeen.title}>{lastSeen.label}</dd>
            </div>
          </dl>
        </section>

        <div className="mt-4 grid items-start gap-4 lg:grid-cols-2">
          <Panel
            id="plan"
            title="Plan"
            hint={pro
              ? `Your license key was emailed after checkout. It works on up to ${PRO_MACS} Macs. Paste it in HeyKiki’s welcome tour.`
              : 'This Google account does not sign you into the Mac app. Buy a key, then paste it in HeyKiki’s welcome tour.'}
          >
            {pro ? (
              <p className="text-[14px] leading-[1.55] text-ink-2">
                Voice is included: {voiceDay} spoken characters a day, {voiceMonth} a month. See what you’ve used in HeyKiki → Settings → Pro.
              </p>
            ) : (
              <>
                <p className="text-[14px] leading-[1.55] text-ink-2">
                  Basic is the island and command panel. Pro adds Kiki’s voice. The island stays hidden until a key is pasted.
                </p>
                <div className="mt-4 grid gap-2">
                  <a
                    href={BASIC_CHECKOUT_URL}
                    data-track="checkout:account-basic"
                    className="inline-flex h-10 items-center justify-center rounded-lg border border-[#e0e0dc] bg-white px-4 text-[14px] font-medium text-ink transition hover:bg-wash"
                  >
                    Get Basic · ${BASIC_PRICE}/month
                  </a>
                  <a
                    href={PRO_CHECKOUT_URL}
                    data-track="checkout:account-plan"
                    className="inline-flex h-10 items-center justify-center rounded-lg bg-ink px-4 text-[14px] font-medium text-white transition hover:bg-black"
                  >
                    Try Pro · ${PRO_PRICE}/month
                  </a>
                </div>
                <p className="mt-3 text-[12.5px] leading-[1.5] text-ink-3">
                  Pro includes a 7-day trial. A card is required, and you are charged on day 8 unless you cancel.{' '}
                  <a href={PRO_CHECKOUT_URL} data-track="checkout:account-voice" className="text-ink underline decoration-[#ddd] underline-offset-4">
                    Start the trial
                  </a>
                </p>
              </>
            )}
            <ul className="mt-4 divide-y divide-[#f0f0ec] border-t border-[#f0f0ec]">
              {included.map((f) => (
                <li key={f.id} className="flex items-start gap-2.5 py-2 text-[13.5px] text-ink">
                  <IconCheck className="mt-0.5 size-3.5 shrink-0 text-ink-3" />
                  <span><span className="font-medium">{f.label}</span><span className="text-ink-3"> · {f.hint}</span></span>
                </li>
              ))}
              {locked.map((f) => (
                <li key={f.id} className="flex items-start gap-2.5 py-2 text-[13.5px] text-ink-3">
                  <IconLock className="mt-0.5 size-3.5 shrink-0" />
                  <span><span className="text-ink-2">{f.label}</span> · {f.hint}</span>
                </li>
              ))}
            </ul>
          </Panel>

          <Panel id="mac" title="HeyKiki on your Mac" hint="The app is local. Music, timers, rules and remaining voice live on that Mac, not on this page.">
            <ul className="grid gap-2 text-[14px] leading-[1.55] text-ink-2">
              <li>Download the signed .dmg, open HeyKiki, and pin Kiki to the notch.</li>
              {pro
                ? <li>Paste your emailed license key in the welcome tour. Up to {PRO_MACS} Macs.</li>
                : <li>The Mac app uses a license key, not this Google account.</li>}
            </ul>
            <a
              href={DOWNLOAD_URL}
              data-track="download:account"
              className="mt-5 inline-flex h-10 items-center gap-2 rounded-lg bg-ink px-4 text-[14px] font-medium text-white transition hover:bg-black"
            >
              <AppleLogo className="size-4" /> Download for Mac
            </a>
            <DownloadNote className="mt-3" />
          </Panel>
        </div>

        {account.isOwner && (<>
        <section className="mt-8" aria-label="Website usage">
          <div className="mb-3 flex items-baseline justify-between gap-3">
            <h2 className="text-[13px] font-medium text-ink-3">Website, last 30 days</h2>
            {lastVisit.label !== '—' && <p className="text-[12.5px] text-ink-3">Last visit {lastVisit.label}</p>}
          </div>
          <div className={`${card} grid grid-cols-2 sm:grid-cols-4 sm:divide-x sm:divide-[#eee]`}>
            <Metric label="Page views" value={account.siteLoaded ? fmtInt(site?.pageviews ?? 0) : '–'} sub="While signed in" />
            <Metric label="Sessions" value={account.siteLoaded ? fmtInt(site?.sessions ?? 0) : '–'} sub="Separate visits" />
            <Metric label="Days active" value={account.siteLoaded ? fmtInt(site?.daysActive ?? 0) : '–'} sub="Days you opened the site" />
            <Metric label="Voice" value={pro ? 'On' : 'Pro'} sub={pro ? `${voiceDay} characters a day` : 'Voice is a Pro feature'} />
          </div>
        </section>

        <div className="mt-4 grid items-start gap-4 lg:grid-cols-[minmax(0,1.4fr)_minmax(240px,0.8fr)]">
          <Panel title="Pages" hint="Signed-in visits only. Anonymous visits stay off this page.">
            {!account.siteLoaded ? (
              <Empty>Website activity could not be loaded just now. Try refresh in a minute.</Empty>
            ) : !site || site.pageviews === 0 ? (
              <Empty>No signed-in page views in the last 30 days.</Empty>
            ) : (
              <>
                <Spark series={site.series} />
                <p className="mt-2 text-[12px] text-ink-3">
                  {site.series[0]?.day} → {site.series[site.series.length - 1]?.day}
                </p>
                <div className="mt-4">
                  <BarList
                    color="bg-ink/8"
                    rows={site.pages.map((p) => ({ key: p.path, label: p.path, value: p.views }))}
                    empty="No pages yet."
                  />
                </div>
              </>
            )}
          </Panel>
          <div className="grid gap-4">
            <Panel title="Devices">
              {emptySite || !site ? (
                <Empty>Nothing to show yet.</Empty>
              ) : (
                <BarList
                  color="bg-ink/8"
                  rows={site.devices.map((d) => ({ key: d.label, label: d.label.replace(/\b\w/g, (c) => c.toUpperCase()), value: d.count }))}
                />
              )}
            </Panel>
            <Panel title="Countries" hint="Country header only. The address is never stored.">
              {emptySite || !site ? (
                <Empty>Nothing to show yet.</Empty>
              ) : (
                <BarList
                  color="bg-ink/8"
                  rows={site.countries.map((c) => ({
                    key: c.label,
                    label: <span>{flag(c.label === 'unknown' ? null : c.label)} {countryName(c.label)}</span>,
                    value: c.count,
                  }))}
                />
              )}
            </Panel>
          </div>
        </div>

        <section id="activity" className="mt-4 scroll-mt-6">
          <Panel title="Recent activity" hint="Latest signed-in events on this website.">
            {!account.siteLoaded ? (
              <Empty>Activity is unavailable until the server can read your events.</Empty>
            ) : !site || site.recent.length === 0 ? (
              <Empty>No recent events yet.</Empty>
            ) : (
              <ul className="divide-y divide-[#f0f0ec]">
                {site.recent.map((e, i) => (
                  <li key={e.id ?? `${e.created_at}-${i}`} className="flex flex-col gap-0.5 py-2.5 sm:flex-row sm:items-baseline sm:justify-between sm:gap-6">
                    <p className="min-w-0 text-[14px] text-ink">{activityLine(e)}</p>
                    <p className="shrink-0 text-[12.5px] tabular-nums text-ink-3" title={absWhen(e.created_at)}>
                      {fmtAgo(e.created_at)} · {e.path ?? '—'}
                    </p>
                  </li>
                ))}
              </ul>
            )}
          </Panel>
        </section>

        </>)}

        <p className="mt-8 text-[13px] leading-[1.6] text-ink-3">
          This Google sign-in is for the website. Cancel, refunds or a lost license key:{' '}
          <a className="text-ink underline decoration-[#ddd] underline-offset-4" href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
          {' · '}
          <Link href="/privacy" className="text-ink underline decoration-[#ddd] underline-offset-4">Privacy</Link>
          {' · '}
          <Link href="/terms" className="text-ink underline decoration-[#ddd] underline-offset-4">Terms</Link>
          {' · '}
          <Link href="/refunds" className="text-ink underline decoration-[#ddd] underline-offset-4">Refunds</Link>
        </p>
      </main>
    </AppShell>
  )
}
