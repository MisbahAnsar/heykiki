import Image from 'next/image'
import { GhostMark } from './GhostMark'
import { AppleLogo, IconArrow, IconBattery, IconCalendar, IconDownload, IconTimer } from './Icons'
import { SmartLink } from './SmartLink'
import { Tile, type Tint } from './Tile'
import { DownloadNote } from './DownloadNote'
import { DOWNLOAD_URL } from '@/lib/site'

function Chip({ dot, children }: { dot: string; children: React.ReactNode }) {
  return (
    <span className="mx-0.5 inline-flex translate-y-[-1px] items-center gap-1.5 rounded-full border border-line bg-white px-2.5 py-0.5 align-middle text-[15px] font-medium text-ink shadow-[0_1px_2px_rgb(0_0_0/0.04)]">
      <span className="size-2 rounded-full" style={{ background: dot }} aria-hidden="true" />
      {children}
    </span>
  )
}

export function Hero() {
  return (
    <section className="relative pt-28 sm:pt-32" aria-labelledby="hero-title">
      <div className="wrap flex flex-col items-center text-center">
        <p className="inline-flex items-center gap-2 rounded-full border border-line bg-wash/80 px-3 py-1 text-[13px] font-medium text-ink-2">
          available on
          <span className="inline-flex items-center gap-1 text-ink"><AppleLogo className="size-3" /> macOS</span>
          <span aria-hidden="true">·</span>
          Apple silicon · macOS 14+
        </p>

        <h1 id="hero-title" className="mt-7 text-[clamp(54px,10.5vw,132px)] font-medium leading-[0.92] tracking-[-0.055em] text-balance">
          meet{' '}
          <span className="relative isolate mx-[0.04em] inline-grid size-[0.82em] -translate-y-[0.1em] place-items-center align-baseline">
            {/* only the blue tile turns; the ghost on top stays upright */}
            <span
              aria-hidden="true"
              className="absolute inset-0 -z-10 animate-tile-spin rounded-[0.24em] bg-gradient-to-b from-[#7cc0ff] to-[#3b82f6] shadow-[0_10px_30px_-10px_rgb(59_130_246/0.7),inset_0_2px_0_rgb(255_255_255/0.45)] motion-reduce:animate-none"
            />
            <GhostMark className="w-[66%] text-white" eyes="#1b2a4a" />
          </span>{' '}
          heykiki
        </h1>

        <p className="mt-7 max-w-[640px] text-[19px] leading-[1.6] text-ink-2 text-pretty sm:text-[20px]">
          a tiny ghost in your notch that runs your mac’s day. <Chip dot="#1fb866">music</Chip> <Chip dot="#ff7d1f">timers</Chip> and{' '}
          <Chip dot="#ff5c5c">meetings</Chip> live in the island. basic unlocks the command panel. pro is when kiki talks back — hold ⌃space, or “hey kiki” once you turn it on.
        </p>

        <div className="mt-9 flex flex-wrap items-center justify-center gap-3">
          <SmartLink
            href={DOWNLOAD_URL}
            data-track="download:hero"
            className="group inline-flex h-12 items-center gap-2 rounded-full bg-ink pl-5 pr-6 text-[15.5px] font-medium text-white shadow-[0_10px_24px_-10px_rgb(0_0_0/0.6)] transition hover:bg-black"
          >
            <AppleLogo className="size-4" />
            download for mac
          </SmartLink>
          <SmartLink
            href="#pricing"
            data-track="nav:hero-pricing"
            className="inline-flex h-12 items-center gap-2 rounded-full bg-wash px-6 text-[15.5px] font-medium text-ink transition hover:bg-[#ededea]"
          >
            see pricing <IconArrow className="size-4" />
          </SmartLink>
        </div>
        <p className="mt-4 text-[13.5px] text-ink-3">Apple silicon Macs (M1 or later) · macOS 14 or later · not on the App Store, straight from us · paste a basic or pro key to show the island</p>
        <DownloadNote className="mt-1.5" />
      </div>

      <HeroStage />
    </section>
  )
}

const hours = ['8am', '9', '10', '11', '12pm', '1', '2', '3', '4', '5', '6', '7pm']

const moments: { time: string; title: string; detail: string; tint: Tint; icon: React.ReactNode }[] = [
  { time: '9:41', title: 'Focus', detail: '24:58 left', tint: 'sun', icon: <IconTimer /> },
  { time: '11:50', title: 'Design sync', detail: 'in 5 min', tint: 'coral', icon: <IconCalendar /> },
  { time: '2:20', title: 'Quarterly report', detail: 'ready in Finder', tint: 'sky', icon: <IconDownload /> },
  { time: '5:30', title: 'Battery', detail: 'charging · 76%', tint: 'leaf', icon: <IconBattery /> },
]

function Wave() {
  return (
    <span className="flex items-end gap-[3px]" aria-hidden="true">
      {[7, 13, 18, 11, 20, 14, 9, 16].map((h, i) => (
        <span key={i} className="w-[3px] rounded-full bg-gradient-to-b from-[#ffd7a3] to-sun" style={{ height: h }} />
      ))}
    </span>
  )
}

function KikiNote() {
  return (
    <div className="rounded-[24px] bg-white/92 p-5 text-left shadow-[0_24px_50px_-24px_rgb(20_40_70/0.45)] ring-1 ring-white backdrop-blur-md sm:p-6">
      <div className="flex items-center justify-between gap-3 text-[12px] text-ink-3">
        <span className="inline-flex items-center gap-1.5 font-medium text-ink">
          <GhostMark className="size-4" eyes="#1b2a4a" />
          kiki
          <span className="rounded-full bg-sun px-1.5 py-px font-mono text-[9px] font-semibold tracking-wide text-white">pro</span>
        </span>
        <span className="font-mono">just now</span>
      </div>
      <p className="mt-3 text-[16px] leading-[1.45] text-ink sm:text-[17px]">
        “morning! design sync is at 11:55. want a 50-minute focus block before it?”
      </p>
      <div className="mt-4 flex items-center justify-between gap-3">
        <Wave />
        <span className="flex shrink-0 gap-1.5">
          <span className="rounded-full bg-ink px-3.5 py-1.5 text-[12.5px] font-medium text-white">start focus</span>
          <span className="rounded-full bg-wash px-3.5 py-1.5 text-[12.5px] font-medium text-ink">later</span>
        </span>
      </div>
    </div>
  )
}

function DayCard({ time, title, detail, tint, icon }: (typeof moments)[number]) {
  return (
    <div className="flex items-center gap-3 rounded-[20px] bg-white/92 px-3.5 py-3 text-left shadow-[0_18px_40px_-22px_rgb(20_40_70/0.4)] ring-1 ring-white backdrop-blur-md">
      <Tile tint={tint} size="sm">{icon}</Tile>
      <span className="min-w-0">
        <span className="block truncate text-[14px] font-medium tracking-[-0.01em] text-ink">{title}</span>
        <span className="mt-0.5 block font-mono text-[11.5px] text-ink-3">{time} · {detail}</span>
      </span>
    </div>
  )
}

function HeroStage() {
  return (
    <div className="mx-auto mt-14 max-w-[1100px] px-3 sm:mt-16 sm:px-6">
      <div className="relative isolate overflow-hidden rounded-[28px] shadow-[0_30px_80px_-36px_rgb(20_40_70/0.45)] sm:rounded-[36px]" role="img" aria-label="A Saturday with HeyKiki: a morning note from Kiki, then focus, a meeting, a finished download and the battery">
        <Image src="/sky/hero.jpg" alt="" fill priority sizes="100vw" className="-z-10 object-cover object-[center_30%]" />
        <div className="pointer-events-none absolute inset-0 -z-10 bg-[linear-gradient(180deg,rgb(255_255_255/0.16),transparent_22%,rgb(20_40_20/0.08))]" />

        <div className="relative border-b border-white/35 bg-[linear-gradient(180deg,rgb(255_255_255/0.28),rgb(255_255_255/0.08))] px-5 pb-2.5 pt-4 backdrop-blur-md sm:px-8" aria-hidden="true">
          <div className="relative h-12">
            <div className="absolute inset-x-0 bottom-0 h-px bg-white/70" />
            <div className="absolute inset-x-0 bottom-0 flex items-end justify-between">
              {hours.map((h, i) => (
                <span key={h} className="flex w-0 flex-col items-center">
                  <span className={`mb-1.5 whitespace-nowrap font-mono text-[11px] font-medium text-white drop-shadow-[0_1px_1px_rgb(30_40_60/0.35)] ${i === 1 || i === 2 ? 'invisible' : i % 2 ? 'hidden sm:inline' : ''}`}>{h}</span>
                  <span className={`w-px bg-white/90 ${i % 2 ? 'h-1.5' : 'h-2.5'}`} />
                </span>
              ))}
            </div>
            <span className="absolute top-0 z-10 flex -translate-x-1/2 flex-col items-center" style={{ left: '15.3%' }}>
              <span className="whitespace-nowrap rounded-full bg-sun px-2 py-0.5 font-mono text-[10px] font-semibold text-white shadow-[0_6px_14px_-4px_rgb(255_125_31/0.85)]">now · 9:41</span>
              <span className="h-3 w-[2px] rounded-full bg-sun" />
            </span>
          </div>
        </div>

        <div className="mx-auto max-w-[440px] px-4 pb-4 pt-8 sm:pt-10">
          <KikiNote />
        </div>

        <ul className="flex snap-x snap-mandatory gap-3 overflow-x-auto px-4 pb-6 [scrollbar-width:none] sm:grid sm:grid-cols-2 sm:overflow-visible sm:px-6 sm:pb-8 lg:grid-cols-4 [&::-webkit-scrollbar]:hidden">
          {moments.map((m) => (
            <li key={m.title} className="w-[78%] shrink-0 snap-center sm:w-auto">
              <DayCard {...m} />
            </li>
          ))}
        </ul>
      </div>
    </div>
  )
}
