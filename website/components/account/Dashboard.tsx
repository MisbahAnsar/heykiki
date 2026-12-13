import type { ReactNode } from 'react'
import Link from 'next/link'
import { AppShell, KpiIcon, ShineFrame } from '@/components/app/chrome'
import { AppleLogo, IconCheck, IconLaptop, IconLock, IconWave } from '@/components/Icons'
import { BarList, Empty, Pill, Stat } from '@/components/analytics/ui'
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

const shell = 'mx-auto w-full max-w-[1180px]'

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

function Card({ title, hint, action, children, className = '' }: {
  title?: string
  hint?: string
  action?: ReactNode
  children: ReactNode
  className?: string
}) {
  return (
    <section className={`app-surface min-w-0 rounded-[24px] p-5 ${className}`}>
      {(title || action) && (
        <div className="mb-4 flex items-start justify-between gap-3">
          <div className="min-w-0">
            {title && <h2 className="text-[15px] font-semibold tracking-[-0.02em] text-ink">{title}</h2>}
            {hint && <p className="mt-0.5 text-[13px] leading-[1.5] text-pretty text-ink-3">{hint}</p>}
          </div>
          {action}
        </div>
      )}
      {children}
    </section>
  )
}

function Spark({ series }: { series: { day: string; views: number }[] }) {
  const max = Math.max(...series.map((s) => s.views), 1)
  const track = 96
  return (
    <div className="flex h-[96px] items-end gap-[3px]" role="img" aria-label="Page views over the last 30 days">
      {series.map((s) => {
        const px = s.views === 0 ? 3 : Math.max(8, Math.round((s.views / max) * track))
        return (
          <div key={s.day} className="group relative flex h-full min-w-0 flex-1 items-end" title={`${s.day}: ${s.views}`}>
            <span className="pointer-events-none absolute bottom-full left-1/2 z-10 mb-1 hidden -translate-x-1/2 whitespace-nowrap rounded-md bg-ink px-1.5 py-0.5 text-[11px] text-white group-hover:block">
              {s.day.slice(5)} · {s.views}
            </span>
            <div className={`w-full rounded-t-[3px] ${s.views ? 'bg-sun/80' : 'bg-line'}`} style={{ height: px }} />
          </div>
        )
      })}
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

  return (
    <AppShell
      product="Account"
      nav={[
        { id: 'profile', label: 'Profile', href: '#profile', active: true },
        { id: 'plan', label: 'Plan', href: '#plan' },
        { id: 'mac', label: 'Mac app', href: '#mac' },
        { id: 'activity', label: 'Activity', href: '#activity' },
        ...(account.isOwner ? [{ id: 'analytics', label: 'Analytics', href: '/analytics' }] : []),
      ]}
      tools={
        <form action="/auth/signout" method="post">
          <button type="submit" data-track="signout:account" className="inline-flex h-8 items-center rounded-full bg-ink px-3.5 text-[13px] font-medium text-white transition hover:bg-black">
            Sign out
          </button>
        </form>
      }
      footer={
        <div className="grid gap-2">
          <Link href="/" className="text-white/70 hover:text-white">heykiki.lol</Link>
          <a href={`mailto:${CONTACT_EMAIL}`} className="text-white/70 hover:text-white">{CONTACT_EMAIL}</a>
        </div>
      }
    >
      <main id="main" className={`${shell} pb-10`}>
        <section id="profile" className="scroll-mt-6">
        <ShineFrame>
          <div className="relative overflow-hidden">
            <div className="h-24 bg-[linear-gradient(120deg,#ffb26a_0%,#ffd9b8_38%,#c9ddff_100%)] sm:h-28" aria-hidden="true" />
            <div className="px-5 pb-5 sm:px-6 sm:pb-6">
            <div className="-mt-10 flex flex-col gap-4 sm:-mt-12 sm:flex-row sm:items-end sm:justify-between">
              <div className="flex min-w-0 items-end gap-4">
                {account.avatar ? (
                  /* eslint-disable-next-line @next/next/no-img-element */
                  <img
                    src={account.avatar}
                    alt=""
                    referrerPolicy="no-referrer"
                    className="size-[80px] rounded-[22px] border-4 border-white object-cover shadow-[0_12px_28px_-10px_rgb(255_125_31/0.55)] sm:size-[88px]"
                  />
                ) : (
                  <span className="inline-grid size-[80px] place-items-center rounded-[22px] border-4 border-white bg-ink text-[22px] font-semibold text-white shadow-[0_12px_28px_-10px_rgb(19_19_22/0.4)] sm:size-[88px] sm:text-[24px]" aria-hidden="true">
                    {initials(account.name, account.email)}
                  </span>
                )}
                <div className="min-w-0 pb-0.5">
                  <h1 className="truncate text-[26px] font-semibold leading-tight tracking-[-0.03em] text-ink sm:text-[32px]">
                    {account.name || 'Your account'}
                  </h1>
                  <p className="mt-0.5 truncate text-[14.5px] text-ink-2">{account.email || 'Signed in'}</p>
                  <p className="mt-1 text-[12.5px] text-ink-3">Signed in with Google · website only</p>
                </div>
              </div>
              <Pill tone={pro ? 'sun' : 'wash'}>{pro ? 'HeyKiki Pro' : 'No Mac license'}</Pill>
            </div>

            <dl className="mt-5 grid gap-3 border-t border-line pt-4 sm:grid-cols-3">
              <div>
                <dt className="text-[11.5px] font-semibold uppercase tracking-[0.06em] text-ink-3">Member since</dt>
                <dd className="mt-1 text-[14.5px] font-medium text-ink">{memberDate(account.memberSince)}</dd>
              </div>
              <div>
                <dt className="text-[11.5px] font-semibold uppercase tracking-[0.06em] text-ink-3">Last sign-in</dt>
                <dd className="mt-1 text-[14.5px] font-medium text-ink" title={lastSignIn.title}>{lastSignIn.label}</dd>
              </div>
              <div>
                <dt className="text-[11.5px] font-semibold uppercase tracking-[0.06em] text-ink-3">Last seen here</dt>
                <dd className="mt-1 text-[14.5px] font-medium text-ink" title={lastSeen.title}>{lastSeen.label}</dd>
              </div>
            </dl>
          </div>
          </div>
        </ShineFrame>
        </section>

        <section className="mt-5 grid grid-cols-2 gap-3 xl:grid-cols-4" aria-label="Website usage">
          <Stat label="Page views · 30 days" value={account.siteLoaded ? fmtInt(site?.pageviews ?? 0) : '–'} tick={account.siteLoaded ? (site?.pageviews ?? 0) : undefined} sub="On heykiki.lol while signed in" accent="#ff7d1f" icon={<KpiIcon.views />} />
          <Stat label="Sessions · 30 days" value={account.siteLoaded ? fmtInt(site?.sessions ?? 0) : '–'} tick={account.siteLoaded ? (site?.sessions ?? 0) : undefined} sub="Separate visits from this account" accent="#8d5cf0" icon={<KpiIcon.sessions />} />
          <Stat label="Days active · 30 days" value={account.siteLoaded ? fmtInt(site?.daysActive ?? 0) : '–'} tick={account.siteLoaded ? (site?.daysActive ?? 0) : undefined} sub="Days you opened the site" accent="#2f7bf2" icon={<KpiIcon.users />} />
          <Stat
            label="Kiki’s voice"
            value={pro ? 'On' : 'Pro'}
            sub={pro ? `${fmtInt(DEFAULT_LIMITS.pro.voice.day)} characters a day` : 'Voice in and out is Pro'}
            accent={pro ? '#1fb866' : '#ff5c5c'}
            icon={<KpiIcon.voice />}
          />
        </section>

        <div className="mt-5 grid items-start gap-5 xl:grid-cols-[minmax(0,1.45fr)_minmax(280px,0.9fr)]">
          <Card
            title="Website activity"
            hint={`Signed-in visits on heykiki.lol · last 30 days${lastVisit.label !== '—' ? ` · last visit ${lastVisit.label}` : ''}. Anonymous visits stay off this page.`}
          >
            {!account.siteLoaded ? (
              <Empty>Website activity could not be loaded just now. Try refresh in a minute.</Empty>
            ) : !site || site.pageviews === 0 ? (
              <Empty>No signed-in page views in the last 30 days. Browse the site while signed in and they will land here.</Empty>
            ) : (
              <>
                <Spark series={site.series} />
                <p className="mt-2 text-[12px] text-ink-3">
                  {site.series[0]?.day} → {site.series[site.series.length - 1]?.day}
                </p>
                <h3 className="mt-5 text-[13px] font-semibold text-ink">Pages</h3>
                <div className="mt-2">
                  <BarList
                    rows={site.pages.map((p) => ({ key: p.path, label: p.path, value: p.views }))}
                    empty="No pages yet."
                  />
                </div>
              </>
            )}
          </Card>
          <div className="grid gap-5">
            <Card title="Devices" hint="From this account’s signed-in visits.">
              {!account.siteLoaded || !site || site.pageviews === 0 ? (
                <Empty>Nothing to show yet.</Empty>
              ) : (
                <BarList
                  color="bg-sky/20"
                  rows={site.devices.map((d) => ({ key: d.label, label: d.label.replace(/\b\w/g, (c) => c.toUpperCase()), value: d.count }))}
                />
              )}
            </Card>
            <Card title="Countries" hint="Country header only. The address is never stored.">
              {!account.siteLoaded || !site || site.pageviews === 0 ? (
                <Empty>Nothing to map yet.</Empty>
              ) : (
                <BarList
                  color="bg-grape/20"
                  rows={site.countries.map((c) => ({
                    key: c.label,
                    label: <span>{flag(c.label === 'unknown' ? null : c.label)} {countryName(c.label)}</span>,
                    value: c.count,
                  }))}
                />
              )}
            </Card>
          </div>
        </div>

        <div className="mt-5 grid items-start gap-5 lg:grid-cols-2">
          <section id="plan" className="scroll-mt-6">
            <Card
              title="Plan"
              hint={pro ? 'Pro is a license key, emailed after checkout. Paste it in HeyKiki → Settings.' : 'This Google account does not log you into the Mac app. Buy a key, then paste it in HeyKiki → Settings.'}
            >
              {pro ? (
                <div className="relative overflow-hidden rounded-2xl bg-ink p-4 text-white">
                  <span className="pointer-events-none absolute -right-6 -top-8 size-28 rounded-full bg-[radial-gradient(circle,#ff7d1f88,transparent_70%)]" aria-hidden="true" />
                  <p className="relative text-[15px] font-semibold">You’re on Pro. Thank you.</p>
                  <p className="relative mt-1.5 text-[13.5px] leading-[1.55] text-white/70">
                    Your license key was emailed when you subscribed. It works on up to {PRO_MACS} Macs. Voice in and out is included, within generous daily limits.
                  </p>
                </div>
              ) : (
                <div className="rounded-xl bg-wash p-4">
                  <p className="text-[15px] font-semibold text-ink">No key on this account yet</p>
                  <p className="mt-1.5 text-[13.5px] leading-[1.55] text-ink-2">
                    Basic is the island and command panel. Pro adds Kiki’s voice. The island stays hidden until a key is pasted.
                  </p>
                  <div className="mt-4 grid gap-2">
                    <a
                      href={BASIC_CHECKOUT_URL}
                      data-track="checkout:account-basic"
                      className="inline-flex h-10 items-center justify-center rounded-lg border border-line bg-white px-4 text-[14px] font-medium text-ink transition hover:bg-wash"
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
                  <p className="mt-2 text-[12.5px] leading-[1.5] text-ink-3">Pro includes a 7-day trial. Card required; you won’t be charged until day 8. Cancel anytime before then.</p>
                </div>
              )}
              <ul className="mt-4 grid gap-2">
                {included.map((f) => (
                  <li key={f.id} className="flex items-start gap-2.5 text-[13.5px] text-ink">
                    <IconCheck className="mt-0.5 size-4 shrink-0 text-leaf" />
                    <span><span className="font-medium">{f.label}</span><span className="text-ink-3"> · {f.hint}</span></span>
                  </li>
                ))}
                {locked.map((f) => (
                  <li key={f.id} className="flex items-start gap-2.5 text-[13.5px] text-ink-3">
                    <IconLock className="mt-0.5 size-4 shrink-0" />
                    <span><span className="font-medium text-ink-2">{f.label}</span> · {f.hint}</span>
                  </li>
                ))}
              </ul>
            </Card>
          </section>

          <div className="grid gap-5">
            <section id="mac" className="scroll-mt-6">
              <Card title="HeyKiki on your Mac" hint="The app is local. This website account does not sign you into it." action={<IconLaptop className="size-5 text-ink-2" />}>
                <ul className="grid gap-2 text-[14px] leading-[1.55] text-ink-2">
                  <li>Download the signed .dmg, open HeyKiki, and pin Kiki to the notch.</li>
                  <li>Voice remaining, music, timers and rules live on that Mac — not here.</li>
                  {pro
                    ? <li>Paste your emailed license key in Settings → Pro. Up to {PRO_MACS} Macs.</li>
                    : <li>Sign-in here is only for this website. The Mac app uses a license key, not this Google account.</li>}
                </ul>
                <a
                  href={DOWNLOAD_URL}
                  data-track="download:account"
                  className="mt-5 inline-flex h-11 items-center gap-2 rounded-lg bg-ink px-5 text-[14.5px] font-medium text-white transition hover:bg-black"
                >
                  <AppleLogo className="size-4" /> Download for Mac
                </a>
                <DownloadNote className="mt-3" />
              </Card>
            </section>

            <Card
              title="Kiki’s voice"
              hint={pro ? `${fmtInt(DEFAULT_LIMITS.pro.voice.day)} spoken characters a day, ${fmtInt(DEFAULT_LIMITS.pro.voice.month)} a month. Paste your license key in HeyKiki on your Mac.` : 'Voice is a Pro feature. Basic and no-key installs have no spoken voice.'}
              action={<IconWave className="size-5 text-sun" />}
            >
              <div className="rounded-xl bg-wash p-4">
                <div className="flex items-end justify-between gap-3">
                  <div>
                    <p className="text-[11.5px] font-semibold uppercase tracking-[0.06em] text-ink-3">This month</p>
                    <p className="mt-1 font-mono text-[28px] font-medium leading-none tracking-[-0.04em] text-ink tabular-nums">
                      {pro ? 'Included' : 'Locked'}
                    </p>
                  </div>
                  <p className="max-w-[220px] text-right text-[12.5px] leading-[1.45] text-ink-3">
                    See what you’ve used in HeyKiki › Settings › Pro. This website doesn’t show it.
                  </p>
                </div>
                <div className="mt-4 h-2 overflow-hidden rounded-full bg-line" aria-hidden="true">
                  {pro ? (
                    <div className="h-full w-full rounded-full bg-sun" />
                  ) : (
                    <div className="h-full w-full rounded-full bg-[repeating-linear-gradient(90deg,#ffd9b8_0_10px,#f6f6f3_10px_18px)]" />
                  )}
                </div>
              </div>
              {!pro && (
                <p className="mt-4 text-[13.5px] leading-[1.55] text-ink-2">
                  Need spoken voice, briefs and rewrites?{' '}
                  <a href={PRO_CHECKOUT_URL} data-track="checkout:account-voice" className="font-medium text-ink underline decoration-line underline-offset-4">
                    Start a 7-day Pro trial · ${PRO_PRICE}/month
                  </a>
                </p>
              )}
            </Card>
          </div>
        </div>

        <section id="activity" className="mt-5 scroll-mt-6">
          <Card title="Recent activity" hint="Latest signed-in events on this website. Scroll depth is hidden to keep the list readable.">
            {!account.siteLoaded ? (
              <Empty>Activity is unavailable until the server can read your events.</Empty>
            ) : !site || site.recent.length === 0 ? (
              <Empty>No recent events yet.</Empty>
            ) : (
              <ul className="divide-y divide-line/70">
                {site.recent.map((e, i) => (
                  <li key={e.id ?? `${e.created_at}-${i}`} className="flex flex-col gap-0.5 py-2.5 sm:flex-row sm:items-baseline sm:justify-between sm:gap-4">
                    <p className="min-w-0 text-[13.5px] text-ink">{activityLine(e)}</p>
                    <p className="shrink-0 font-mono text-[12px] tabular-nums text-ink-3" title={absWhen(e.created_at)}>
                      {fmtAgo(e.created_at)} · {e.path ?? '—'}
                    </p>
                  </li>
                ))}
              </ul>
            )}
          </Card>
        </section>

        <Card title="Account" hint="Questions, billing and sign-out." className="mt-5">
          <ul className="grid gap-2 text-[14px] leading-[1.55] text-ink-2">
            <li>This Google sign-in is for the website. Anyone can make an account.</li>
            <li>
              Cancel, refunds or a lost license key:{' '}
              <a className="font-medium text-ink underline decoration-line underline-offset-4" href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
            </li>
            <li>
              <Link href="/privacy" className="font-medium text-ink underline decoration-line underline-offset-4">Privacy</Link>
              {' · '}
              <Link href="/terms" className="font-medium text-ink underline decoration-line underline-offset-4">Terms</Link>
              {' · '}
              <Link href="/refunds" className="font-medium text-ink underline decoration-line underline-offset-4">Refunds</Link>
            </li>
          </ul>
        </Card>
      </main>
    </AppShell>
  )
}
