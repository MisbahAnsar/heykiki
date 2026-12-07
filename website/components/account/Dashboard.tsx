import Link from 'next/link'
import { GhostTile } from '@/components/GhostMark'
import { Footer } from '@/components/Footer'
import { AppleLogo, IconCheck, IconLaptop, IconLock, IconWave } from '@/components/Icons'
import { BarList, Empty, Panel, Pill, Stat } from '@/components/analytics/ui'
import { describe, flag, fmtAgo, fmtInt, plural } from '@/lib/analytics/format'
import type { ActivityRow } from '@/lib/analytics/types'
import type { AccountView } from '@/lib/account/data'
import { PRO_MACS } from '@/lib/account/stats'
import { DownloadNote } from '@/components/DownloadNote'
import { CONTACT_EMAIL, DOWNLOAD_URL, PRO_CHECKOUT_URL, PRO_PRICE } from '@/lib/site'

const regionNames = typeof Intl !== 'undefined' && 'DisplayNames' in Intl ? new Intl.DisplayNames(['en'], { type: 'region' }) : null
function countryName(code: string): string {
  if (code === 'unknown') return 'unknown'
  try { return regionNames?.of(code) ?? code } catch { return code }
}

function when(iso: string | null): string {
  if (!iso) return '-'
  const ago = fmtAgo(iso)
  const abs = new Date(iso).toLocaleString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })
  return ago ? `${ago} · ${abs}` : abs
}

function since(iso: string | null): string {
  if (!iso) return '-'
  const t = Date.parse(iso)
  if (!Number.isFinite(t)) return '-'
  const days = Math.max(0, Math.floor((Date.now() - t) / 86_400_000))
  const date = new Date(t).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
  if (days <= 0) return `today · ${date}`
  if (days < 30) return `${plural(days, 'day')} · ${date}`
  return date
}

function activityLine(e: { type: string; name: string | null; path: string | null }): string {
  const text = describe({ type: e.type, name: e.name, path: e.path, detail: null, value: null } as Pick<ActivityRow, 'type' | 'name' | 'path' | 'detail' | 'value'>)
  return text || e.type
}

function Spark({ series }: { series: { day: string; views: number }[] }) {
  const max = Math.max(...series.map((s) => s.views), 1)
  const track = 108
  return (
    <div className="flex h-[108px] items-end gap-[3px]" role="img" aria-label="page views over the last 30 days">
      {series.map((s) => {
        const px = s.views === 0 ? 4 : Math.max(10, Math.round((s.views / max) * track))
        return (
          <div key={s.day} className="group relative flex h-full min-w-0 flex-1 items-end" title={`${s.day}: ${s.views}`}>
            <span className="pointer-events-none absolute bottom-full left-1/2 z-10 mb-1 hidden -translate-x-1/2 whitespace-nowrap rounded-md bg-ink px-1.5 py-0.5 text-[11px] text-white group-hover:block">
              {s.day.slice(5)} · {s.views}
            </span>
            <div
              className={`w-full rounded-t-[3px] ${s.views ? 'bg-sun/80' : 'bg-line'}`}
              style={{ height: px }}
            />
          </div>
        )
      })}
    </div>
  )
}

export function AccountDashboard({ account }: { account: AccountView }) {
  const pro = account.plan === 'pro'
  const site = account.site
  const voiceUnlocked = account.features.filter((f) => f.free || pro)
  const voiceLocked = account.features.filter((f) => !f.free && !pro)

  return (
    <div className="min-h-dvh bg-[#fbfbf9]">
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center justify-between gap-3">
          <Link href="/" className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
            <GhostTile className="size-8" />
            heykiki
          </Link>
          <div className="flex items-center gap-2 text-[14px] font-medium">
            {account.isOwner && <Link href="/analytics" className="hidden rounded-full px-3 py-2 text-ink-2 transition hover:text-ink sm:block">site analytics</Link>}
            <Link href="/" className="rounded-full px-3 py-2 text-ink-2 transition hover:text-ink">home</Link>
            <form action="/auth/signout" method="post">
              <button type="submit" data-track="signout:account" className="inline-flex h-9 items-center rounded-full bg-wash px-4 text-ink transition hover:bg-[#ededea]">sign out</button>
            </form>
          </div>
        </div>
      </header>

      <main id="main" className="wrap py-8 sm:py-12">
        <p className="text-[13px] font-medium uppercase tracking-[0.14em] text-ink-3">your dashboard</p>
        <div className="mt-3 flex flex-col gap-5 sm:flex-row sm:items-end sm:justify-between">
          <div className="flex min-w-0 items-center gap-4">
            {account.avatar ? (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img src={account.avatar} alt="" referrerPolicy="no-referrer" className="size-16 rounded-full border border-line sm:size-[72px]" />
            ) : (
              <GhostTile className="size-16 sm:size-[72px]" />
            )}
            <div className="min-w-0">
              <h1 className="truncate text-[clamp(28px,4vw,42px)] font-medium leading-[1.05] tracking-[-0.04em] text-ink">{account.name || 'you'}</h1>
              <p className="mt-1 truncate text-[15px] text-ink-2">{account.email || 'signed in'}</p>
            </div>
          </div>
          <span className="self-start"><Pill tone={pro ? 'sun' : 'wash'}>{pro ? 'heykiki pro' : 'free plan'}</Pill></span>
        </div>

        <dl className="mt-6 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          <div className="rounded-[20px] border border-line bg-white px-4 py-3">
            <dt className="text-[12.5px] text-ink-3">member since</dt>
            <dd className="mt-1 text-[14.5px] font-medium text-ink">{since(account.memberSince)}</dd>
          </div>
          <div className="rounded-[20px] border border-line bg-white px-4 py-3">
            <dt className="text-[12.5px] text-ink-3">last sign-in</dt>
            <dd className="mt-1 text-[14.5px] font-medium text-ink">{when(account.lastSignIn)}</dd>
          </div>
          <div className="rounded-[20px] border border-line bg-white px-4 py-3">
            <dt className="text-[12.5px] text-ink-3">last seen here</dt>
            <dd className="mt-1 text-[14.5px] font-medium text-ink">{when(account.lastSeen)}</dd>
          </div>
          <div className="rounded-[20px] border border-line bg-white px-4 py-3">
            <dt className="text-[12.5px] text-ink-3">website last visit</dt>
            <dd className="mt-1 text-[14.5px] font-medium text-ink">{site?.lastVisit ? when(site.lastVisit) : '-'}</dd>
          </div>
        </dl>

        <section className="mt-8 grid gap-3 sm:grid-cols-2 lg:grid-cols-4" aria-label="usage snapshot">
          <Stat label="page views · 30 days" value={account.siteLoaded ? fmtInt(site?.pageviews ?? 0) : '-'} sub="on heykiki.lol while signed in" />
          <Stat label="sessions · 30 days" value={account.siteLoaded ? fmtInt(site?.sessions ?? 0) : '-'} sub="separate visits from this account" />
          <Stat label="days active · 30 days" value={account.siteLoaded ? fmtInt(site?.daysActive ?? 0) : '-'} sub="days you opened the site" />
          <Stat
            label="kiki’s voice this month"
            value={pro ? '∞' : fmtInt(account.voice.cap)}
            sub={pro ? 'no monthly cap on pro' : `${account.voice.month} · counted on your mac`}
          />
        </section>

        <div className="mt-6 grid items-start gap-4 lg:grid-cols-[1.15fr_0.85fr]">
          <Panel
            title="kiki’s natural voice"
            hint={pro ? 'unlimited on this account. paste your license key in heykiki on your mac.' : `${fmtInt(account.voice.cap)} characters a month on free. ${plural(account.voice.daysLeft, 'day')} left in ${account.voice.month}.`}
            action={<IconWave className="size-5 text-sun" />}
          >
            <div className="rounded-[18px] bg-wash p-4">
              <div className="flex items-end justify-between gap-3">
                <div>
                  <p className="text-[12.5px] font-medium text-ink-3">monthly allowance</p>
                  <p className="mt-1 font-mono text-[32px] font-medium leading-none tracking-[-0.04em] text-ink tabular-nums">
                    {pro ? 'unlimited' : `${fmtInt(account.voice.cap)}`}
                  </p>
                </div>
                <p className="text-right text-[12.5px] leading-[1.45] text-ink-3">
                  used characters live in<br />heykiki on your mac
                </p>
              </div>
              <div className="mt-4 h-2.5 overflow-hidden rounded-full bg-line" aria-hidden="true">
                {pro ? (
                  <div className="h-full w-full rounded-full bg-sun" />
                ) : (
                  <div className="h-full w-full rounded-full bg-[repeating-linear-gradient(90deg,#ffd9b8_0_10px,#f6f6f3_10px_18px)]" />
                )}
              </div>
              <p className="mt-3 text-[13px] leading-[1.55] text-ink-2">
                {pro
                  ? `your license works on up to ${PRO_MACS} macs. remaining voice is not capped, so this bar stays full.`
                  : 'heykiki on your mac keeps the running total (settings → pro) and resets on the 1st of the month. this website cannot read that number - it never leaves your computer.'}
              </p>
            </div>

            <div className="mt-4 grid gap-3 sm:grid-cols-2">
              <div>
                <p className="text-[12.5px] font-medium uppercase tracking-[0.08em] text-ink-3">uses characters</p>
                <ul className="mt-2 grid gap-1.5 text-[13.5px] text-ink-2">
                  <li>every sentence kiki speaks in her natural voice</li>
                  <li>spoken alerts, briefs and recap on pro</li>
                  <li>the “hear kiki” preview and her introduction</li>
                </ul>
              </div>
              <div>
                <p className="text-[12.5px] font-medium uppercase tracking-[0.08em] text-ink-3">does not use characters</p>
                <ul className="mt-2 grid gap-1.5 text-[13.5px] text-ink-2">
                  <li>the island, music, timers, battery, clipboard</li>
                  <li>your speech-to-text - that stays on the mac</li>
                  <li>typing, shortcuts and app control on pro</li>
                </ul>
              </div>
            </div>

            {!pro && (
              <p className="mt-4 text-[13.5px] leading-[1.55] text-ink-2">
                need more voice, briefs and rewrites?{' '}
                <a href={PRO_CHECKOUT_URL} data-track="checkout:account-voice" className="font-medium text-ink underline decoration-line underline-offset-4">
                  start a 7-day trial · ${PRO_PRICE}/month
                </a>
                <span className="mt-1 block text-[12.5px] text-ink-3">card required. you won’t be charged until day 8. cancel anytime before then.</span>
              </p>
            )}
          </Panel>

          <Panel title="your plan" hint={pro ? 'pro is a license key, emailed after checkout.' : 'the notch is free forever. pro is a key you paste into the mac app.'}>
            {pro ? (
              <div className="rounded-[18px] bg-ink p-4 text-white">
                <p className="text-[15px] font-semibold">you’re on pro. thank you.</p>
                <p className="mt-1.5 text-[13.5px] leading-[1.55] text-white/70">
                  your license key was emailed when you subscribed. open heykiki → settings → pro to paste it. up to {PRO_MACS} macs.
                </p>
              </div>
            ) : (
              <div className="rounded-[18px] bg-wash p-4">
                <p className="text-[15px] font-semibold text-ink">free · the island on your mac</p>
                <p className="mt-1.5 text-[13.5px] leading-[1.55] text-ink-2">
                  kiki’s voice is included, with {fmtInt(account.voice.cap)} characters a month. rules, rewrites, briefs and app control wait on pro.
                </p>
                <a
                  href={PRO_CHECKOUT_URL}
                  data-track="checkout:account-plan"
                  className="mt-4 inline-flex h-10 items-center rounded-full bg-ink px-4 text-[14px] font-medium text-white transition hover:bg-black"
                >
                  start free trial
                </a>
                <p className="mt-2 text-[12.5px] leading-[1.5] text-ink-3">7-day free trial. card required, you won’t be charged until day 8. cancel anytime before then.</p>
              </div>
            )}
            <ul className="mt-4 grid gap-2">
              {voiceUnlocked.map((f) => (
                <li key={f.id} className="flex items-start gap-2.5 text-[13.5px] text-ink">
                  <IconCheck className="mt-0.5 size-4 shrink-0 text-leaf" />
                  <span><span className="font-medium">{f.label}</span><span className="text-ink-3"> · {f.hint}</span></span>
                </li>
              ))}
              {voiceLocked.map((f) => (
                <li key={f.id} className="flex items-start gap-2.5 text-[13.5px] text-ink-3">
                  <IconLock className="mt-0.5 size-4 shrink-0" />
                  <span><span className="font-medium text-ink-2">{f.label}</span> · {f.hint}</span>
                </li>
              ))}
            </ul>
          </Panel>
        </div>

        <div className="mt-4 grid gap-4 lg:grid-cols-2">
          <Panel title="website activity" hint="signed-in visits on heykiki.lol · last 30 days. anonymous visits stay off this page.">
            {!account.siteLoaded ? (
              <Empty>website activity could not be loaded just now. try refresh in a minute.</Empty>
            ) : !site || site.pageviews === 0 ? (
              <Empty>no signed-in page views in the last 30 days. browse the site while signed in and they will land here.</Empty>
            ) : (
              <>
                <Spark series={site.series} />
                <p className="mt-2 text-[12px] text-ink-3">
                  {site.series[0]?.day} → {site.series[site.series.length - 1]?.day}
                </p>
                <h3 className="mt-5 text-[13px] font-medium text-ink">pages</h3>
                <div className="mt-2">
                  <BarList
                    rows={site.pages.map((p) => ({ key: p.path, label: p.path, value: p.views }))}
                    empty="no pages yet."
                  />
                </div>
              </>
            )}
          </Panel>

          <Panel title="where you browse from" hint="device and country from this account’s signed-in visits.">
            {!account.siteLoaded || !site || site.pageviews === 0 ? (
              <Empty>nothing to map yet - this fills in after you use the site signed in.</Empty>
            ) : (
              <div className="grid gap-5">
                <div>
                  <h3 className="mb-2 text-[13px] font-medium text-ink">devices</h3>
                  <BarList
                    color="bg-sky/20"
                    rows={site.devices.map((d) => ({ key: d.label, label: d.label, value: d.count }))}
                  />
                </div>
                <div>
                  <h3 className="mb-2 text-[13px] font-medium text-ink">countries</h3>
                  <BarList
                    color="bg-grape/20"
                    rows={site.countries.map((c) => ({
                      key: c.label,
                      label: <span>{flag(c.label === 'unknown' ? null : c.label)} {countryName(c.label)}</span>,
                      value: c.count,
                    }))}
                  />
                </div>
              </div>
            )}
          </Panel>
        </div>

        <Panel className="mt-4" title="recent activity" hint="latest signed-in events on this website. scroll depth is hidden to keep the list readable.">
          {!account.siteLoaded ? (
            <Empty>activity is unavailable until the server can read your events.</Empty>
          ) : !site || site.recent.length === 0 ? (
            <Empty>no recent events yet.</Empty>
          ) : (
            <ul className="divide-y divide-line/70">
              {site.recent.map((e, i) => (
                <li key={e.id ?? `${e.created_at}-${i}`} className="flex flex-col gap-0.5 py-2.5 sm:flex-row sm:items-baseline sm:justify-between sm:gap-4">
                  <p className="min-w-0 text-[13.5px] text-ink">{activityLine(e)}</p>
                  <p className="shrink-0 font-mono text-[12px] tabular-nums text-ink-3">{fmtAgo(e.created_at)} · {e.path ?? '-'}</p>
                </li>
              ))}
            </ul>
          )}
        </Panel>

        <div className="mt-4 grid gap-4 lg:grid-cols-2">
          <Panel title="heykiki on your mac" hint="the app is local. this website account does not log you into the mac app." action={<IconLaptop className="size-5 text-ink-2" />}>
            <ul className="grid gap-2 text-[14px] leading-[1.55] text-ink-2">
              <li>download the .dmg (signed and notarized; it opens normally), open heykiki, and pin kiki to the notch.</li>
              <li>voice remaining, music, timers and rules live on that mac - not in this dashboard.</li>
              {pro
                ? <li>paste your emailed license key in settings → pro. it works on up to {PRO_MACS} macs.</li>
                : <li>no account is required to use the free island. sign-in here is only for this website.</li>}
            </ul>
            <a
              href={DOWNLOAD_URL}
              data-track="download:account"
              className="mt-5 inline-flex h-11 items-center gap-2 rounded-full bg-ink px-5 text-[14.5px] font-medium text-white transition hover:bg-black"
            >
              <AppleLogo className="size-4" /> download for mac
            </a>
            <DownloadNote className="mt-3" />
          </Panel>

          <Panel title="account" hint="questions, billing and sign-out.">
            <ul className="grid gap-2 text-[14px] leading-[1.55] text-ink-2">
              <li>this google sign-in is for the website. anyone can make an account.</li>
              <li>
                cancel, refunds or a lost license key:{' '}
                <a className="font-medium text-ink underline decoration-line underline-offset-4" href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
              </li>
              <li>
                <Link href="/privacy" className="font-medium text-ink underline decoration-line underline-offset-4">privacy</Link>
                {' · '}
                <Link href="/terms" className="font-medium text-ink underline decoration-line underline-offset-4">terms</Link>
                {' · '}
                <Link href="/refunds" className="font-medium text-ink underline decoration-line underline-offset-4">refunds</Link>
              </li>
            </ul>
            <form action="/auth/signout" method="post" className="mt-5">
              <button type="submit" data-track="signout:account-footer" className="inline-flex h-11 items-center rounded-full bg-wash px-5 text-[14.5px] font-medium text-ink transition hover:bg-[#ededea]">
                sign out
              </button>
            </form>
          </Panel>
        </div>
      </main>
      <Footer />
    </div>
  )
}
