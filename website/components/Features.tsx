import Image from 'next/image'
import { InlineTile, Tile, type Tint } from './Tile'
import {
  IconBattery, IconCalendar, IconClipboard, IconDownload, IconHeadphones, IconMusic, IconTimer, IconVolume, IconBell, IconSparkle,
} from './Icons'

export function WorksWith() {
  const items: [string, string][] = [
    ['spotify app', '#1fb866'], ['spotify in brave', '#ff7d1f'], ['apple calendar', '#ff5c5c'], ['google meet', '#2f7bf2'],
    ['zoom', '#2f7bf2'], ['teams', '#8d5cf0'], ['airpods', '#6b6b74'],
  ]
  return (
    <div className="wrap mt-10 flex flex-col items-center gap-4 sm:mt-12 md:flex-row md:justify-between">
      <span className="text-[14px] font-medium text-ink-2">works with</span>
      <ul className="flex flex-wrap items-center justify-center gap-x-6 gap-y-2 text-[14.5px] font-medium text-ink">
        {items.map(([name, c]) => (
          <li key={name} className="inline-flex items-center gap-2">
            <span className="size-2.5 rounded-[4px]" style={{ background: c }} aria-hidden="true" />
            {name}
          </li>
        ))}
        <li className="text-ink-3">no extensions, no logins</li>
      </ul>
    </div>
  )
}

export function Statement() {
  return (
    <section className="wrap py-24 sm:py-32" aria-label="What HeyKiki does">
      <p className="max-w-[1040px] text-[clamp(34px,5.2vw,64px)] font-medium leading-[1.08] tracking-[-0.045em] text-balance">
        hover the notch <InlineTile tint="ink"><IconSparkle /></InlineTile> and it opens into an island with your music{' '}
        <InlineTile tint="leaf"><IconMusic /></InlineTile>, timers <InlineTile tint="sun"><IconTimer /></InlineTile> and the little things your mac
        wants to tell you <InlineTile tint="sky"><IconBell /></InlineTile>.{' '}
        <span className="text-ink-3">no new app to open. it’s right where you already look.</span>
      </p>
    </section>
  )
}

type Feature = { tint: Tint; icon: React.ReactNode; title: string; text: string; shot?: { src: string; w: number; h: number; alt: string }; pill?: React.ReactNode }

const small: Feature[] = [
  { tint: 'leaf', icon: <IconBattery />, title: 'battery', text: 'charger in or out, and a heads-up at 20% and 10%.', shot: { src: '/island/battery.png', w: 700, h: 156, alt: 'Charging, 76%' } },
  { tint: 'sky', icon: <IconDownload />, title: 'downloads', text: 'the moment a file finishes. click to show it in finder.', shot: { src: '/island/download.png', w: 700, h: 156, alt: 'Download finished notice' } },
  { tint: 'coral', icon: <IconCalendar />, title: 'calendar', text: 'your next meeting 5 minutes early, with a join button for meet, zoom and teams.', shot: { src: '/island/calendar.png', w: 700, h: 156, alt: 'Meeting in 5 minutes with Join' } },
  { tint: 'grape', icon: <IconClipboard />, title: 'clipboard', text: 'a quick clip of what you copied. passwords and api keys are skipped.', pill: <MiniPill icon={<IconClipboard className="size-3.5" />} label="copied · heykiki.lol/pricing" /> },
  { tint: 'sky', icon: <IconHeadphones />, title: 'bluetooth', text: 'airpods, keyboards and mice say hi when they connect.', pill: <MiniPill icon={<IconHeadphones className="size-3.5" />} label="AirPods Pro connected" /> },
  { tint: 'teal', icon: <IconVolume />, title: 'volume', text: 'the level and mute, right in the notch where your eyes already are.', pill: <MiniPill icon={<IconVolume className="size-3.5" />} label="volume" bar /> },
]

function MiniPill({ icon, label, bar = false }: { icon: React.ReactNode; label: string; bar?: boolean }) {
  return (
    <div className="mx-auto flex h-[39px] w-full max-w-[350px] items-center gap-2.5 rounded-b-[20px] bg-black px-4 text-[12.5px] font-medium text-white shadow-[0_14px_26px_-10px_rgb(10_30_60/0.5)]">
      <span className="grid size-6 place-items-center rounded-full bg-white/12 text-white/90">{icon}</span>
      <span className="truncate">{label}</span>
      {bar && (
        <span className="ml-auto h-1.5 w-28 overflow-hidden rounded-full bg-white/20" aria-hidden="true">
          <span className="block h-full w-[62%] rounded-full bg-white" />
        </span>
      )}
    </div>
  )
}

function SkyCard({ children, className = '', image = '/sky/soft.jpg' }: { children: React.ReactNode; className?: string; image?: string }) {
  return (
    <div className={`relative isolate overflow-hidden rounded-[22px] ${className}`}>
      <Image src={image} alt="" fill sizes="(min-width: 1024px) 560px, 100vw" className="-z-10 object-cover" />
      <div className="absolute inset-0 -z-10 bg-[radial-gradient(70%_80%_at_0%_0%,rgb(255_228_178/0.7),transparent_70%)]" />
      {children}
    </div>
  )
}

export function Features() {
  return (
    <section id="features" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="features-title">
      <div className="grid gap-6 md:grid-cols-2 md:items-end">
        <h2 id="features-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">
          everything lives
          <br />
          in the notch.
        </h2>
        <p className="max-w-[440px] text-[17px] leading-[1.6] text-ink-2 md:justify-self-end">
          free, forever. a native mac app, light on battery, that only shows up when there’s something worth seeing — then gets out of the way.
        </p>
      </div>

      <div className="mt-12 grid gap-4 lg:grid-cols-2">
        <article className="rounded-[26px] bg-wash p-6 sm:p-7">
          <div className="flex items-center gap-3"><Tile tint="leaf"><IconMusic /></Tile><h3 className="text-[21px] font-semibold tracking-[-0.02em]">music</h3></div>
          <p className="mt-3 max-w-[460px] text-[15.5px] leading-[1.6] text-ink-2">spotify from the desktop app or open.spotify.com in brave. artwork, progress, play, pause and skip, without a spotify login or a browser extension.</p>
          <SkyCard className="mt-6 grid h-[240px] place-items-start justify-center sm:h-[270px]">
            <Image src="/island/music.png" width={840} height={344} alt="Island showing Midnight City by M83 with playback controls" className="h-auto w-[min(420px,88%)] drop-shadow-[0_18px_30px_rgb(10_30_60/0.4)]" sizes="420px" />
          </SkyCard>
        </article>
        <article className="rounded-[26px] bg-wash p-6 sm:p-7">
          <div className="flex items-center gap-3"><Tile tint="sun"><IconTimer /></Tile><h3 className="text-[21px] font-semibold tracking-[-0.02em]">focus timers</h3></div>
          <p className="mt-3 max-w-[460px] text-[15.5px] leading-[1.6] text-ink-2">25/5 or any length you like. the countdown takes the island while it runs, your music keeps playing, and a soft chime says you’re done.</p>
          <SkyCard className="mt-6 grid h-[240px] place-items-start justify-center sm:h-[270px]" image="/sky/strip-gold.jpg">
            <Image src="/island/timer.png" width={800} height={278} alt="Focus timer, 24:58 remaining" className="h-auto w-[min(400px,88%)] drop-shadow-[0_18px_30px_rgb(10_30_60/0.4)]" sizes="400px" />
          </SkyCard>
        </article>
      </div>

      <div className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {small.map((f) => (
          <article key={f.title} className="flex flex-col rounded-[24px] bg-wash p-6">
            <div className="flex items-center gap-3"><Tile tint={f.tint}>{f.icon}</Tile><h3 className="text-[18px] font-semibold tracking-[-0.02em]">{f.title}</h3></div>
            <p className="mt-3 text-[15px] leading-[1.6] text-ink-2">{f.text}</p>
            <SkyCard className="mt-5 flex h-[120px] items-start justify-center px-4">
              {f.shot ? (
                <Image src={f.shot.src} width={f.shot.w} height={f.shot.h} alt={f.shot.alt} className="h-auto w-[min(330px,100%)] drop-shadow-[0_14px_24px_rgb(10_30_60/0.4)]" sizes="330px" />
              ) : (
                f.pill
              )}
            </SkyCard>
          </article>
        ))}
      </div>
    </section>
  )
}
