import { NotchVideoCard } from './NotchVideoCard'
import { PanelShowcase } from './PanelShowcase'
import { InlineTile, Tile, type Tint } from './Tile'
import {
  IconBattery, IconCalendar, IconClipboard, IconDownload, IconHeadphones, IconMusic, IconTimer, IconVolume, IconBell, IconSparkle, IconWave,
} from './Icons'

export function WorksWith() {
  const items: [string, string][] = [
    ['spotify app', '#1fb866'], ['apple music', '#ff5c9d'], ['spotify in brave', '#ff7d1f'], ['apple calendar', '#ff5c5c'], ['google meet', '#2f7bf2'],
    ['zoom', '#2f7bf2'], ['teams', '#8d5cf0'], ['airpods', '#6b6b74'],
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

type Feature = { tint: Tint; icon: React.ReactNode; title: string; text: string; clip: string; alt: string }

const small: Feature[] = [
  { tint: 'leaf', icon: <IconBattery />, title: 'battery', clip: 'battery', alt: 'The notch opening to say charging, 76%', text: 'charger in or out, and a heads-up at 20% and 10%.' },
  { tint: 'sky', icon: <IconDownload />, title: 'downloads', clip: 'downloads', alt: 'The notch opening to say launch-notes.pdf has downloaded', text: 'the moment a file finishes. click to show it in finder.' },
  { tint: 'coral', icon: <IconCalendar />, title: 'calendar', clip: 'calendar', alt: 'The notch counting down to Design sync, with a Join button', text: 'your next meeting about 5 minutes early (you can change that), with a join button for meet, zoom and teams.' },
  { tint: 'grape', icon: <IconClipboard />, title: 'clipboard', clip: 'clipboard', alt: 'The notch showing the text that was just copied', text: 'a quick clip of what you copied. passwords and api keys are skipped.' },
  { tint: 'sky', icon: <IconHeadphones />, title: 'bluetooth', clip: 'bluetooth', alt: 'The notch saying AirPods Pro connected, with battery levels', text: 'airpods, keyboards and mice say hi when they connect.' },
  { tint: 'teal', icon: <IconVolume />, title: 'volume', clip: 'volume', alt: 'The notch showing the volume bar moving, then muted', text: 'turn it on and the level and mute show in the notch. it is off until you do, and macOS still shows its own volume popup.' },
  { tint: 'grape', icon: <IconSparkle />, title: 'always there', clip: 'always-there', alt: 'The ghost in the closed notch beside a meeting, music and a timer in turn', text: 'a little ghost sits in the closed notch with one thing worth knowing: a timer, a meeting soon or your music. it stays over full-screen apps, and you can switch it off.' },
  { tint: 'sun', icon: <IconWave />, title: 'just say it', clip: 'just-say-it', alt: 'The notch listening to “hey kiki, volume 20%”, then answering', text: 'pro: hold ⌃space, or turn on hands-free “hey kiki” (beta). play a song, set the volume or a timer, or ask a question. your music pauses while you talk, and saying “hey kiki” again cuts in.' },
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
          a native mac app, light on battery, that only shows up when there’s something worth seeing - then gets out of the way. paste a basic or pro key to show the island.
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

      <div className="mt-4 flex snap-x snap-mandatory gap-3 overflow-x-auto pb-3 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden sm:grid sm:grid-cols-2 sm:gap-4 sm:overflow-visible sm:pb-0 lg:grid-cols-3">
        {small.map((f) => (
          <article key={f.title} className="flex w-[86%] shrink-0 snap-start flex-col rounded-[24px] bg-wash p-5 sm:w-auto sm:p-6">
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
