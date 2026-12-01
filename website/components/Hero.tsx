import Image from 'next/image'
import { GhostMark } from './GhostMark'
import { AppleLogo, IconArrow } from './Icons'
import { SmartLink } from './SmartLink'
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
    <section className="relative pt-14 sm:pt-20" aria-labelledby="hero-title">
      <div className="wrap flex flex-col items-center text-center">
        <p className="inline-flex items-center gap-2 rounded-full border border-line bg-wash/80 px-3 py-1 text-[13px] font-medium text-ink-2">
          available on
          <span className="inline-flex items-center gap-1 text-ink"><AppleLogo className="size-3" /> macOS</span>
          <span aria-hidden="true">·</span>
          free for the notch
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
          <Chip dot="#ff5c5c">meetings</Chip> live in the island. say “hey kiki” or hold ⌃space, and she answers, sets timers and changes the volume.
        </p>

        <div className="mt-9 flex flex-wrap items-center justify-center gap-3">
          <SmartLink
            href={DOWNLOAD_URL}
            className="group inline-flex h-12 items-center gap-2 rounded-full bg-ink pl-5 pr-6 text-[15.5px] font-medium text-white shadow-[0_10px_24px_-10px_rgb(0_0_0/0.6)] transition hover:bg-black"
          >
            <AppleLogo className="size-4" />
            download for mac
          </SmartLink>
          <SmartLink
            href="#pricing"
            className="inline-flex h-12 items-center gap-2 rounded-full bg-wash px-6 text-[15.5px] font-medium text-ink transition hover:bg-[#ededea]"
          >
            see pricing <IconArrow className="size-4" />
          </SmartLink>
        </div>
        <p className="mt-4 text-[13.5px] text-ink-3">free forever for the notch · macOS 14 or later · not on the App Store, straight from us</p>
      </div>

      <HeroStage />
    </section>
  )
}

const hours = ['8am', '9', '10', '11', '12pm', '1', '2', '3', '4', '5', '6', '7pm']

function Tag({ time, children }: { time: string; children: React.ReactNode }) {
  return (
    <span className="mb-2 inline-flex items-center gap-1.5 rounded-full bg-white/80 px-2.5 py-1 font-mono text-[11px] font-medium text-ink shadow-[0_2px_8px_-2px_rgb(20_50_90/0.25)] backdrop-blur">
      <span className="size-1.5 rounded-full bg-sun" aria-hidden="true" />
      {time} · {children}
    </span>
  )
}

function IslandShot({ src, w, h, alt, className = '' }: { src: string; w: number; h: number; alt: string; className?: string }) {
  return (
    <Image
      src={src}
      width={w}
      height={h}
      alt={alt}
      className={`h-auto drop-shadow-[0_18px_30px_rgb(10_30_60/0.35)] ${className}`}
      sizes="(min-width: 1024px) 420px, 80vw"
    />
  )
}

function HeroStage() {
  return (
    <div className="mx-auto mt-14 max-w-[1320px] px-3 sm:mt-16 sm:px-6">
      <div className="relative isolate overflow-hidden rounded-[28px] sm:rounded-[36px]" role="img" aria-label="HeyKiki's Island in a MacBook notch, with focus timer, meeting, download and battery notices floating over a bright sky">
        <Image src="/sky/hero.jpg" alt="" fill priority sizes="100vw" className="-z-10 object-cover" />
        {/* warm bloom */}
        <div className="pointer-events-none absolute inset-0 -z-10 bg-[radial-gradient(60%_70%_at_12%_0%,rgb(255_226_170/0.75),transparent_70%),radial-gradient(40%_50%_at_100%_100%,rgb(255_190_140/0.35),transparent_70%)]" />

        {/* day timeline ruler (the "runs your mac's day" playhead) */}
        <div className="relative h-12 border-b border-white/50 bg-white/20 backdrop-blur-[2px]" aria-hidden="true">
          <div className="absolute inset-x-5 bottom-0 flex h-full items-end justify-between sm:inset-x-8">
            {Array.from({ length: 45 }).map((_, i) => (
              <span key={i} className={`w-px bg-white/80 ${i % 4 === 0 ? 'h-3.5' : 'h-2'}`} />
            ))}
          </div>
          <div className="absolute inset-x-5 top-2 flex justify-between font-mono text-[10.5px] font-medium text-white sm:inset-x-8">
            {hours.map((h, i) => (
              <span key={h} className={i % 2 ? 'hidden sm:inline' : ''}>{h}</span>
            ))}
          </div>
        </div>
        <div className="pointer-events-none absolute top-0 z-20 hidden h-[58%] w-px animate-playhead bg-sun sm:block" style={{ left: '46%' }} aria-hidden="true">
          <span className="absolute -left-[7px] top-8 h-4 w-[15px] rounded-[4px] bg-sun shadow-[0_2px_8px_rgb(255_125_31/0.6)]" />
          <span className="absolute left-3 top-8 rounded-md bg-sun px-1.5 py-0.5 font-mono text-[10px] font-semibold text-white">now</span>
        </div>

        {/* dashed guides */}
        <div className="pointer-events-none absolute inset-0 hidden lg:block" aria-hidden="true">
          <span className="dash-v absolute top-12 h-[30%] w-px" style={{ left: '15%' }} />
          <span className="dash-v absolute top-12 h-[22%] w-px" style={{ left: '85%' }} />
          <span className="dash-h absolute h-px w-[18%]" style={{ left: '2%', top: '72%' }} />
          <span className="dash-h absolute h-px w-[18%]" style={{ right: '2%', top: '64%' }} />
        </div>

        <div className="relative px-4 pb-0 pt-10 sm:px-8 sm:pt-14">
          {/* floating island moments */}
          <div className="absolute left-[3%] top-[17%] z-10 hidden w-[23%] animate-float lg:block" style={{ ['--r' as string]: '-2deg' }}>
            <Tag time="9:41">focus</Tag>
            <IslandShot src="/island/timer.png" w={800} h={278} alt="Focus timer in the Island: 24:58 left" />
          </div>
          <div className="absolute right-[3%] top-[14%] z-10 hidden w-[21%] animate-float-slow lg:block" style={{ ['--r' as string]: '2deg' }}>
            <Tag time="11:50">meeting</Tag>
            <IslandShot src="/island/calendar.png" w={700} h={156} alt="Meeting in 5 minutes with a Join button" />
          </div>
          <div className="absolute left-[4%] top-[58%] z-10 hidden w-[20%] animate-float-slow lg:block" style={{ ['--r' as string]: '1.5deg' }}>
            <Tag time="2:20">downloads</Tag>
            <IslandShot src="/island/download.png" w={700} h={156} alt="A finished download notice" />
          </div>
          <div className="absolute right-[4%] top-[50%] z-10 hidden w-[19%] animate-float lg:block" style={{ ['--r' as string]: '-1.5deg' }}>
            <Tag time="5:30">battery</Tag>
            <IslandShot src="/island/battery.png" w={700} h={156} alt="Charging at 76%" />
          </div>

          {/* phones: a clean stack (island, Kiki, then swipeable moments) instead of a cramped miniature Mac */}
          <div className="pb-6 sm:hidden">
            <div className="mx-auto w-[92%] max-w-[360px]">
              <IslandShot src="/island/music.png" w={840} h={344} alt="HeyKiki's Island playing Midnight City by M83, with play controls" className="drop-shadow-[0_20px_30px_rgb(10_30_60/0.45)]" />
            </div>
            <div className="mx-auto mt-5 w-full max-w-[360px] rounded-2xl bg-[#121318]/90 p-4 text-left text-white shadow-[0_20px_40px_-12px_rgb(0_0_0/0.5)] backdrop-blur">
              <div className="flex items-center justify-between text-[11px] text-white/60">
                <span className="inline-flex items-center gap-1.5 font-medium text-white"><GhostMark className="size-3.5 text-white" />kiki <span className="rounded bg-sun px-1.5 py-px font-mono text-[9.5px] font-semibold text-white">pro</span></span>
                <span className="font-mono">just now</span>
              </div>
              <p className="mt-2 text-[14px] leading-snug">“morning! design sync is at 11:55. want a 50‑minute focus block before it?”</p>
              <div className="mt-3 flex items-center gap-[3px]" aria-hidden="true">
                {[6, 12, 18, 10, 22, 14, 8, 16, 20, 9, 13, 6].map((h, i) => (
                  <span key={i} className="w-[3px] rounded-full bg-gradient-to-b from-[#ffc46b] to-sun" style={{ height: h }} />
                ))}
                <span className="ml-auto flex gap-1.5">
                  <span className="whitespace-nowrap rounded-full bg-white px-3 py-1.5 text-[12px] font-semibold text-ink">start focus</span>
                  <span className="rounded-full bg-white/10 px-3 py-1.5 text-[12px] font-medium">later</span>
                </span>
              </div>
            </div>
            <ul className="-mx-4 mt-6 flex snap-x snap-mandatory gap-3 overflow-x-auto px-4 pb-2 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
              {[
                { t: '9:41', l: 'focus', src: '/island/timer.png', w: 800, h: 278, alt: 'Focus timer in the Island: 24:58 left' },
                { t: '11:50', l: 'meeting', src: '/island/calendar.png', w: 700, h: 156, alt: 'Meeting in 5 minutes with a Join button' },
                { t: '2:20', l: 'downloads', src: '/island/download.png', w: 700, h: 156, alt: 'A finished download notice' },
                { t: '5:30', l: 'battery', src: '/island/battery.png', w: 700, h: 156, alt: 'Charging at 76%' },
              ].map((m) => (
                <li key={m.l} className="w-[78%] shrink-0 snap-center">
                  <Tag time={m.t}>{m.l}</Tag>
                  <IslandShot src={m.src} w={m.w} h={m.h} alt={m.alt} />
                </li>
              ))}
            </ul>
          </div>

          {/* the Mac (tablet and desktop) */}
          <div className="relative mx-auto hidden w-full max-w-[720px] sm:block lg:w-[54%]">
            <div className="relative overflow-hidden rounded-t-[22px] border-[9px] border-b-0 border-[#0c0d10] bg-[#0c0d10] shadow-[0_30px_80px_-20px_rgb(10_30_60/0.55)] sm:rounded-t-[28px] sm:border-[12px] sm:border-b-0">
              <div className="relative aspect-[16/10.5] overflow-hidden rounded-t-[12px] sm:rounded-t-[16px]">
                <Image src="/sky/soft.jpg" alt="" fill sizes="(min-width: 1024px) 720px, 92vw" className="object-cover" />
                <div className="absolute inset-0 bg-[radial-gradient(70%_60%_at_20%_0%,rgb(255_230_180/0.6),transparent_70%)]" />
                {/* menu bar */}
                <div className="absolute inset-x-0 top-0 flex h-[22px] items-center justify-between bg-white/40 px-3 text-[10px] font-semibold text-ink/80 backdrop-blur-md sm:h-7 sm:text-[11.5px]">
                  <span className="flex items-center gap-3"><AppleLogo className="size-3" /><span>Finder</span><span className="hidden font-medium sm:inline">File</span><span className="hidden font-medium sm:inline">Edit</span><span className="hidden font-medium sm:inline">View</span></span>
                  <span className="flex items-center gap-3 font-medium"><GhostMark className="size-3.5" eyes="#f2f2f2" /><span>Sat 9:41</span></span>
                </div>
                {/* the Island (real screenshot) */}
                <div className="absolute left-1/2 top-0 w-[62%] -translate-x-1/2">
                  <IslandShot src="/island/music.png" w={840} h={344} alt="HeyKiki's Island playing Midnight City by M83, with play controls" className="drop-shadow-[0_20px_30px_rgb(10_30_60/0.45)]" />
                </div>
                {/* Kiki voice card (Pro) */}
                <div className="absolute bottom-[7%] left-[5%] w-[min(300px,62%)] rounded-2xl bg-[#121318]/90 p-3.5 text-left text-white shadow-[0_20px_40px_-12px_rgb(0_0_0/0.5)] backdrop-blur sm:p-4">
                  <div className="flex items-center justify-between text-[11px] text-white/60">
                    <span className="inline-flex items-center gap-1.5 font-medium text-white"><GhostMark className="size-3.5 text-white" />kiki</span>
                    <span className="font-mono">just now</span>
                  </div>
                  <p className="mt-2 text-[12.5px] leading-snug sm:text-[13.5px]">“morning! design sync is at 11:55. want a 50‑minute focus block before it?”</p>
                  <div className="mt-3 flex items-center gap-[3px]" aria-hidden="true">
                    {[6, 12, 18, 10, 22, 14, 8, 16, 20, 9, 13, 6, 11, 17, 7].map((h, i) => (
                      <span key={i} className="w-[3px] rounded-full bg-gradient-to-b from-[#ffc46b] to-sun" style={{ height: h }} />
                    ))}
                    <span className="ml-auto flex gap-1.5">
                      <span className="rounded-full bg-white px-2.5 py-1 text-[11px] font-semibold text-ink">start focus</span>
                      <span className="hidden rounded-full bg-white/10 px-2.5 py-1 text-[11px] font-medium sm:inline">later</span>
                    </span>
                  </div>
                </div>
                <span className="absolute bottom-[8%] right-[5%] hidden rotate-[4deg] rounded-md bg-sun px-2 py-1 font-mono text-[10.5px] font-semibold text-white shadow-lg sm:block">kiki pro</span>
              </div>
            </div>
          </div>

          {/* small screens: a couple of moments under the Mac */}
          <div className="relative -mx-4 hidden gap-3 bg-white/30 px-6 py-6 backdrop-blur-sm sm:-mx-8 sm:grid lg:hidden">
            <div className="mx-auto w-full max-w-[340px]"><Tag time="9:41">focus</Tag><IslandShot src="/island/timer.png" w={800} h={278} alt="Focus timer in the Island" /></div>
            <div className="mx-auto w-full max-w-[300px]"><Tag time="11:50">meeting</Tag><IslandShot src="/island/calendar.png" w={700} h={156} alt="Meeting with a Join button" /></div>
          </div>
        </div>
      </div>
    </div>
  )
}
