import Image from 'next/image'
import { InlineTile, Tile, type Tint } from './Tile'
import {
  IconBattery, IconCalendar, IconClipboard, IconDownload, IconHeadphones, IconMusic, IconTimer, IconVolume, IconBell, IconSparkle, IconWave, IconLaptop,
} from './Icons'

export function WorksWith() {
  const items: [string, string][] = [
    ['spotify app', '#1fb866'], ['spotify in brave', '#ff7d1f'], ['apple calendar', '#ff5c5c'], ['google meet', '#2f7bf2'],
    ['zoom', '#2f7bf2'], ['teams', '#8d5cf0'], ['airpods', '#6b6b74'], ['claude code', '#d97757'],
  ]
  return (
    <div className="wrap mt-10 flex flex-col gap-3 sm:mt-12 md:flex-row md:items-center md:justify-between">
      <span className="text-center text-[13px] font-medium uppercase tracking-[0.08em] text-ink-3 md:text-left md:text-[14px] md:normal-case md:tracking-normal md:text-ink-2">works with</span>
      {/* phones: one swipeable row of chips; desktop: a plain wrapped list */}
      <ul className="flex snap-x snap-mandatory gap-2 overflow-x-auto pb-1 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden md:flex-wrap md:justify-end md:gap-x-6 md:gap-y-2 md:overflow-visible md:pb-0">
        {items.map(([name, c]) => (
          <li key={name} className="inline-flex shrink-0 snap-start items-center gap-2 rounded-full bg-wash px-3.5 py-2 text-[14px] font-medium text-ink md:bg-transparent md:p-0 md:text-[14.5px]">
            <span className="size-2.5 rounded-[4px]" style={{ background: c }} aria-hidden="true" />
            {name}
          </li>
        ))}
        <li className="inline-flex shrink-0 snap-start items-center rounded-full px-3.5 py-2 text-[14px] font-medium text-ink-3 md:p-0 md:text-[14.5px]">no extensions, no logins</li>
      </ul>
    </div>
  )
}

export function Statement() {
  const points: { tint: Tint; icon: React.ReactNode; title: string; text: string }[] = [
    { tint: 'leaf', icon: <IconMusic />, title: 'your music', text: 'what’s playing, with play, pause and skip.' },
    { tint: 'sun', icon: <IconTimer />, title: 'focus timers', text: 'a countdown that stays out of your way.' },
    { tint: 'sky', icon: <IconBell />, title: 'little alerts', text: 'battery, downloads, meetings, airpods.' },
  ]
  return (
    <section className="wrap py-16 sm:py-24 md:py-32" aria-label="What HeyKiki does">
      {/* desktop and tablet: the big sentence */}
      <p className="hidden max-w-[1040px] text-[clamp(34px,5.2vw,64px)] font-medium leading-[1.08] tracking-[-0.045em] text-balance md:block">
        hover the notch <InlineTile tint="ink"><IconSparkle /></InlineTile> and it opens into an island with your music{' '}
        <InlineTile tint="leaf"><IconMusic /></InlineTile>, timers <InlineTile tint="sun"><IconTimer /></InlineTile> and the little things your mac
        wants to tell you <InlineTile tint="sky"><IconBell /></InlineTile>.{' '}
        <span className="text-ink-3">no new app to open. it’s right where you already look.</span>
      </p>
      {/* phones: a short headline and three clear cards */}
      <div className="md:hidden">
        <h2 className="text-[34px] font-medium leading-[1.06] tracking-[-0.04em] text-balance">
          hover the notch.
          <br />
          <span className="text-ink-3">it opens into an island.</span>
        </h2>
        <ul className="mt-7 grid gap-3">
          {points.map((p) => (
            <li key={p.title} className="flex items-center gap-4 rounded-[20px] bg-wash p-4">
              <Tile tint={p.tint} size="lg">{p.icon}</Tile>
              <div>
                <p className="text-[17px] font-semibold tracking-[-0.02em]">{p.title}</p>
                <p className="mt-0.5 text-[14.5px] leading-[1.45] text-ink-2">{p.text}</p>
              </div>
            </li>
          ))}
        </ul>
        <p className="mt-6 text-[15px] text-ink-3">no new app to open. it’s right where you already look.</p>
      </div>
    </section>
  )
}

type Feature = { tint: Tint; icon: React.ReactNode; title: string; text: string; shot?: { src: string; w: number; h: number; alt: string }; pill?: React.ReactNode }

const small: Feature[] = [
  { tint: 'leaf', icon: <IconBattery />, title: 'battery', text: 'charger in or out, and a heads-up at 20% and 10%.', shot: { src: '/island/battery.png', w: 700, h: 156, alt: 'Charging, 76%' } },
  { tint: 'sky', icon: <IconDownload />, title: 'downloads', text: 'the moment a file finishes. click to show it in finder.', shot: { src: '/island/download.png', w: 700, h: 156, alt: 'Download finished notice' } },
  { tint: 'coral', icon: <IconCalendar />, title: 'calendar', text: 'your next meeting about 5 minutes early (you can change that), with a join button for meet, zoom and teams.', shot: { src: '/island/calendar.png', w: 700, h: 156, alt: 'Meeting in 5 minutes with Join' } },
  { tint: 'grape', icon: <IconClipboard />, title: 'clipboard', text: 'a quick clip of what you copied. passwords and api keys are skipped.', pill: <MiniPill icon={<IconClipboard className="size-3.5" />} label="copied · heykiki.lol/pricing" /> },
  { tint: 'sky', icon: <IconHeadphones />, title: 'bluetooth', text: 'airpods, keyboards and mice say hi when they connect.', pill: <MiniPill icon={<IconHeadphones className="size-3.5" />} label="AirPods Pro connected" /> },
  { tint: 'teal', icon: <IconVolume />, title: 'volume', text: 'turn it on and the level and mute show in the notch. it is off until you do, and macOS still shows its own volume popup.', pill: <MiniPill icon={<IconVolume className="size-3.5" />} label="volume" bar /> },
  { tint: 'grape', icon: <IconSparkle />, title: 'always there', text: 'a little ghost sits in the closed notch with one thing worth knowing: a timer, a meeting soon or your music. it stays over full-screen apps, and you can switch it off.', pill: <MiniPill icon={<IconSparkle className="size-3.5" />} label="design sync in 8m" /> },
  { tint: 'sun', icon: <IconWave />, title: 'just say it', text: 'hold ⌃space, or turn on hands-free “hey kiki” (beta). play a song, set the volume or a timer, or ask a question. your music pauses while you talk.', pill: <MiniPill icon={<IconWave className="size-3.5" />} label="hey kiki, volume 20%" /> },
  { tint: 'coral', icon: <IconLaptop />, title: 'claude code', text: 'know when claude code finishes or needs you, and allow or deny its requests from the notch. you connect it yourself and can disconnect any time.', pill: <MiniPill icon={<IconLaptop className="size-3.5" />} label="Claude Code · billing · Done" /> },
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

const stage: Record<Tint, string> = {
  leaf: 'bg-[radial-gradient(90%_80%_at_12%_0%,#ffffff_0%,transparent_58%),linear-gradient(165deg,#f4fbf6_0%,#d7f3e0_100%)]',
  sun: 'bg-[radial-gradient(90%_80%_at_88%_0%,#ffffff_0%,transparent_55%),linear-gradient(165deg,#fff7ee_0%,#ffd8b0_100%)]',
  sky: 'bg-[radial-gradient(90%_80%_at_80%_100%,#ffffff_0%,transparent_55%),linear-gradient(165deg,#f4f8ff_0%,#d5e4fb_100%)]',
  coral: 'bg-[radial-gradient(90%_80%_at_10%_100%,#ffffff_0%,transparent_55%),linear-gradient(165deg,#fff5f2_0%,#ffd2c8_100%)]',
  grape: 'bg-[radial-gradient(90%_80%_at_90%_0%,#ffffff_0%,transparent_55%),linear-gradient(165deg,#f8f5ff_0%,#e4d8fb_100%)]',
  teal: 'bg-[radial-gradient(90%_80%_at_15%_100%,#ffffff_0%,transparent_55%),linear-gradient(165deg,#f3fbfa_0%,#cfeedf_100%)]',
  rose: 'bg-[radial-gradient(90%_80%_at_50%_0%,#ffffff_0%,transparent_55%),linear-gradient(165deg,#fff4f8_0%,#ffd0e0_100%)]',
  butter: 'bg-[radial-gradient(90%_80%_at_50%_100%,#ffffff_0%,transparent_55%),linear-gradient(165deg,#fffbeb_0%,#ffe4a8_100%)]',
  ink: 'bg-[radial-gradient(90%_80%_at_50%_0%,#ffffff_0%,transparent_50%),linear-gradient(165deg,#f6f6f8_0%,#e1e3ea_100%)]',
}

function SkyCard({ tint, children, className = '' }: { tint: Tint; children: React.ReactNode; className?: string }) {
  return (
    <div className={`relative isolate overflow-hidden rounded-[22px] ${stage[tint]} ${className}`}>
      {children}
    </div>
  )
}

export function Features() {
  return (
    <section id="features" data-track-section="features" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="features-title">
      <div className="grid gap-6 md:grid-cols-2 md:items-end">
        <h2 id="features-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">
          everything lives
          <br />
          in the notch.
        </h2>
        <p className="max-w-[440px] text-[17px] leading-[1.6] text-ink-2 md:justify-self-end">
          free, forever. a native mac app, light on battery, that only shows up when there’s something worth seeing - then gets out of the way.
        </p>
      </div>

      <div className="mt-12 grid gap-4 lg:grid-cols-2">
        <article className="rounded-[26px] bg-wash p-6 sm:p-7">
          <div className="flex items-center gap-3"><Tile tint="leaf"><IconMusic /></Tile><h3 className="text-[21px] font-semibold tracking-[-0.02em]">music</h3></div>
          <p className="mt-3 max-w-[460px] text-[15.5px] leading-[1.6] text-ink-2">spotify from the desktop app or open.spotify.com in brave. artwork, progress, play, pause and skip, without a spotify login or a browser extension.</p>
          <SkyCard tint="leaf" className="mt-6 grid h-[170px] place-items-center sm:h-[270px]">
            <Image src="/island/music.png" width={840} height={344} alt="Island showing Midnight City by M83 with playback controls" className="h-auto w-[min(420px,88%)] drop-shadow-[0_18px_30px_rgb(10_30_60/0.4)]" sizes="420px" />
          </SkyCard>
        </article>
        <article className="rounded-[26px] bg-wash p-6 sm:p-7">
          <div className="flex items-center gap-3"><Tile tint="sun"><IconTimer /></Tile><h3 className="text-[21px] font-semibold tracking-[-0.02em]">focus timers</h3></div>
          <p className="mt-3 max-w-[460px] text-[15.5px] leading-[1.6] text-ink-2">25/5 or any length you like. the countdown takes the island while it runs, your music keeps playing, and a soft chime says you’re done.</p>
          <SkyCard tint="sun" className="mt-6 grid h-[170px] place-items-center sm:h-[270px]">
            <Image src="/island/timer.png" width={800} height={278} alt="Focus timer, 24:58 remaining" className="h-auto w-[min(400px,88%)] drop-shadow-[0_18px_30px_rgb(10_30_60/0.4)]" sizes="400px" />
          </SkyCard>
        </article>
      </div>

      <div className="mt-4 flex snap-x snap-mandatory gap-3 overflow-x-auto pb-3 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden sm:grid sm:grid-cols-2 sm:gap-4 sm:overflow-visible sm:pb-0 lg:grid-cols-3">
        {small.map((f) => (
          <article key={f.title} className="flex w-[82%] shrink-0 snap-start flex-col rounded-[24px] bg-wash p-5 sm:w-auto sm:p-6">
            <div className="flex items-center gap-3"><Tile tint={f.tint}>{f.icon}</Tile><h3 className="text-[18px] font-semibold tracking-[-0.02em]">{f.title}</h3></div>
            <p className="mt-3 text-[15px] leading-[1.6] text-ink-2">{f.text}</p>
            <SkyCard tint={f.tint} className="mt-5 flex h-[132px] items-center justify-center px-4">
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
