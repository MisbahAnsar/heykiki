import type { Metadata } from 'next'
import Image from 'next/image'
import Link from 'next/link'
import { GhostMark, GhostTile } from '@/components/GhostMark'
import { AppleLogo } from '@/components/Icons'
import { SmartLink } from '@/components/SmartLink'
import { DownloadNote } from '@/components/DownloadNote'
import { CONTACT_EMAIL, DOWNLOAD_URL } from '@/lib/site'
import { thanksOutcome } from '@/lib/thanks'

// Dodo redirects here after checkout with ?status=… (and sometimes license_key / email).
// The key is emailed - this page never shows it, and never sends query values to analytics.
export const metadata: Metadata = { title: 'Thank you', robots: { index: false, follow: false }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'

type Params = { [k: string]: string | string[] | undefined }
const one = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v) ?? ''

export default async function Thanks({ searchParams }: { searchParams: Promise<Params> }) {
  const p = await searchParams
  const outcome = thanksOutcome(one(p.status).toLowerCase())
  const failed = outcome === 'failure'
  const pending = outcome === 'pending'

  const kicker = failed ? 'ah, not this time.' : 'you’re in.'
  const title = failed ? 'payment not completed.' : 'welcome to heykiki pro.'
  const lead = failed
    ? 'nothing was charged. you can try again from pricing whenever you’re ready.'
    : pending
      ? 'we’ve emailed you your license key. if it isn’t there yet, give it a minute - and peek at spam.'
      : 'we’ve emailed you your license key. paste it in the welcome tour or settings › pro, and the notch shows up right away. then say hi to kiki.'

  return (
    <div className="relative isolate flex min-h-dvh flex-col overflow-hidden">
      <Image src="/sky/scene.jpg" alt="" fill priority sizes="100vw" className="-z-20 object-cover" />
      <div className="absolute inset-0 -z-10 bg-[radial-gradient(70%_80%_at_50%_20%,rgb(255_248_232/0.88),rgb(255_255_255/0.55)_70%,rgb(255_255_255/0.82))]" />

      <header className="wrap flex h-16 shrink-0 items-center justify-between">
        <Link href="/" className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
          <GhostTile className="size-8" />
          heykiki
        </Link>
        <Link href="/" className="text-[14.5px] font-medium text-ink-2 transition hover:text-ink">home</Link>
      </header>

      <main id="main" className="flex flex-1 flex-col items-center justify-center px-6 pb-20 pt-8 text-center">
        <GhostMark className="w-16 animate-float text-white drop-shadow-[0_14px_20px_rgb(20_50_90/0.3)]" eyes="#131316" />
        <p className="mt-7 font-serif text-[22px] italic leading-none tracking-[-0.02em] text-ink-2 sm:text-[26px]">{kicker}</p>
        <h1 className="mt-3 max-w-[16ch] text-[clamp(40px,8vw,84px)] font-medium leading-[0.95] tracking-[-0.05em] text-balance">
          {title}
        </h1>
        <p className="mx-auto mt-6 max-w-[420px] text-[17px] leading-[1.65] text-ink-2 text-pretty">{lead}</p>
        {!failed && (
          <p className="mx-auto mt-4 max-w-[380px] text-[14.5px] leading-[1.6] text-ink-3">
            your 7-day trial has started. you won’t be charged until day 8 - cancel anytime before then.
          </p>
        )}
        {failed ? (
          <SmartLink
            href="/#pricing"
            className="mt-9 inline-flex h-12 items-center rounded-full bg-ink px-6 text-[15.5px] font-medium text-white shadow-[0_12px_28px_-10px_rgb(0_0_0/0.6)] transition hover:bg-black"
          >
            see pricing
          </SmartLink>
        ) : (
          <a
            href={DOWNLOAD_URL}
            data-track="download:thanks"
            className="mt-9 inline-flex h-12 items-center gap-2 rounded-full bg-ink px-6 text-[15.5px] font-medium text-white shadow-[0_12px_28px_-10px_rgb(0_0_0/0.6)] transition hover:bg-black"
          >
            <AppleLogo className="size-4" /> download for mac
          </a>
        )}
        {!failed ? <DownloadNote className="mt-3" /> : null}
        <p className="mt-10 text-[13.5px] text-ink-3">
          questions?{' '}
          <a className="font-medium text-ink underline decoration-line underline-offset-4" href={`mailto:${CONTACT_EMAIL}`}>
            write to us
          </a>
        </p>
      </main>
    </div>
  )
}
