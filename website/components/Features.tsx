import Image from 'next/image'
import { NotchVideoCard } from './NotchVideoCard'
import { PanelShowcase } from './PanelShowcase'
import { InlineTile, Tile, type Tint } from './Tile'
import {
  IconAirpods, IconBattery, IconBell, IconCalendar, IconDownload, IconMusic, IconSparkle, IconTimer,
} from './Icons'

// Each app's own icon (public/icons). AirPods are hardware with no app, so they get a drawn one.
const worksWith: [name: string, icon: string | null][] = [
  ['spotify app', 'spotify'], ['apple music', 'apple-music'], ['spotify in brave', 'brave'], ['apple calendar', 'apple-calendar'],
  ['google meet', 'google-meet'], ['zoom', 'zoom'], ['teams', 'teams'], ['airpods', null],
]

/** App Store artwork is a full square; the icons taken from macOS already carry their own shape. */
const square = new Set(['google-meet', 'zoom', 'teams'])

export function WorksWith() {
  return (
    <div className="wrap mt-14 text-center sm:mt-16">
      <p id="works-with" className="text-[13px] font-medium uppercase tracking-[0.08em] text-ink-3">works with</p>
      <ul aria-labelledby="works-with" className="mx-auto mt-5 flex max-w-[660px] flex-wrap justify-center gap-2 sm:gap-2.5">
        {worksWith.map(([name, icon]) => (
          <li key={name} className="inline-flex items-center gap-2 rounded-full border border-line bg-white py-1.5 pl-2 pr-3.5 text-[14px] font-medium text-ink shadow-[0_1px_2px_rgb(0_0_0/0.04)] sm:text-[14.5px]">
            {icon ? (
              <Image src={`/icons/${icon}.png`} alt="" width={26} height={26} className={square.has(icon) ? 'm-0.5 size-[22px] rounded-[6px] ring-1 ring-black/10' : 'size-[26px]'} />
            ) : (
              <span className="grid size-[26px] place-items-center text-ink"><IconAirpods className="size-[21px]" /></span>
            )}
            {name}
          </li>
        ))}
      </ul>
      <p className="mt-4 text-[14px] text-ink-3">no extensions, no logins</p>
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
        hover the <span className="whitespace-nowrap">notch <InlineTile tint="ink"><IconSparkle /></InlineTile></span> and it opens into an island with your{' '}
        <span className="whitespace-nowrap">music <InlineTile tint="leaf"><IconMusic /></InlineTile>,</span>{' '}
        <span className="whitespace-nowrap">timers <InlineTile tint="sun"><IconTimer /></InlineTile></span> and the little things your mac
        wants to tell <span className="whitespace-nowrap">you <InlineTile tint="sky"><IconBell /></InlineTile>.</span>{' '}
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

type Feature = { tint: Tint; icon: React.ReactNode; title: string; text: string; clip: string; alt: string }

const small: Feature[] = [
  { tint: 'leaf', icon: <IconBattery />, title: 'battery', clip: 'battery', alt: 'The notch opening to say charging, 76%', text: 'charger in or out, and a heads-up at 20% and 10%.' },
  { tint: 'sky', icon: <IconDownload />, title: 'downloads', clip: 'downloads', alt: 'The notch opening to say launch-notes.pdf has downloaded', text: 'the moment a file finishes. click to show it in finder.' },
  { tint: 'coral', icon: <IconCalendar />, title: 'calendar', clip: 'calendar', alt: 'The notch counting down to Design sync, with a Join button', text: 'your next meeting about 5 minutes early (you can change that), with a join button for meet, zoom and teams.' },
]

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
          a native mac app, light on battery, that only shows up when there’s something worth seeing - then gets out of the way.
        </p>
      </div>

      <PanelShowcase />

      <div className="mt-4 grid gap-4 lg:grid-cols-2">
        <article className="rounded-[26px] bg-wash p-6 sm:p-7">
          <div className="flex items-center gap-3"><Tile tint="leaf"><IconMusic /></Tile><h3 className="text-[21px] font-semibold tracking-[-0.02em]">music</h3></div>
          <p className="mt-3 max-w-[460px] text-[15.5px] leading-[1.6] text-ink-2">spotify from the desktop app or open.spotify.com in brave, or apple music from the music app. artwork, progress, play, pause and skip. no logins, no extensions.</p>
          <NotchVideoCard name="music" width={1280} height={640} label="The notch opening into a music player with cover art, moving equalizer bars and a track change" className="-mx-3 mt-6 aspect-video sm:aspect-[2/1]" />
        </article>
        <article className="rounded-[26px] bg-wash p-6 sm:p-7">
          <div className="flex items-center gap-3"><Tile tint="sun"><IconTimer /></Tile><h3 className="text-[21px] font-semibold tracking-[-0.02em]">focus timers</h3></div>
          <p className="mt-3 max-w-[460px] text-[15.5px] leading-[1.6] text-ink-2">25/5 or any length you like. the countdown takes the island while it runs, your music keeps playing, and a soft chime says you’re done.</p>
          <NotchVideoCard name="timer" width={1280} height={640} label="The notch opening into a focus timer that counts down" className="-mx-3 mt-6 aspect-video sm:aspect-[2/1]" />
        </article>
      </div>

      <div className="mt-4 flex snap-x snap-mandatory gap-3 overflow-x-auto pb-3 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden md:grid md:grid-cols-3 md:gap-4 md:overflow-visible md:pb-0">
        {small.map((f) => (
          <article key={f.title} className="flex w-[86%] shrink-0 snap-start flex-col rounded-[24px] bg-wash p-5 sm:w-[48%] sm:p-6 md:w-auto">
            <div className="flex items-center gap-3"><Tile tint={f.tint}>{f.icon}</Tile><h3 className="text-[18px] font-semibold tracking-[-0.02em]">{f.title}</h3></div>
            <p className="mt-3 text-[15px] leading-[1.6] text-ink-2">{f.text}</p>
            {/* in the grid, mt-auto lines the clips up across a row whatever the length of the text above */}
            <div className="pt-5 sm:mt-auto">
              <NotchVideoCard name={f.clip} width={960} height={600} label={f.alt} className="-mx-3 aspect-[4/3] sm:aspect-[16/10]" />
            </div>
          </article>
        ))}
      </div>
    </section>
  )
}
