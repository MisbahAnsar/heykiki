import Image from 'next/image'
import { Tile } from './Tile'
import { IconCheck, IconHand, IconKey, IconLaptop, IconLock, IconMusic, IconWave } from './Icons'

const points = [
  { tint: 'sun' as const, icon: <IconHand />, title: 'kiki asks first', text: 'every permission gets a card that says why, in plain words, and one allow button. nothing turns on behind your back.' },
  { tint: 'sky' as const, icon: <IconLaptop />, title: 'runs on your mac', text: 'no account needed. your speech becomes text on your mac, and your music, clips and calendar stay there.' },
  { tint: 'grape' as const, icon: <IconLock />, title: 'secrets stay secret', text: 'copies from password managers and things that look like api keys are never shown.' },
  { tint: 'leaf' as const, icon: <IconKey />, title: 'your say-so', text: 'no extensions or logins. before kiki sends something, replaces your text or runs a shortcut, she shows it and waits, unless you choose “always allow”.' },
]

export function AsksFirst() {
  return (
    <section className="wrap pb-24 sm:pb-32" aria-labelledby="asks-title">
      <div className="grid items-center gap-12 lg:grid-cols-[1fr_1.15fr]">
        <div>
          <h2 id="asks-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">
            polite by design.
          </h2>
          <p className="mt-4 max-w-[460px] text-[17px] leading-[1.6] text-ink-2">a little ghost should never be creepy. so heykiki explains itself, asks before it acts for you, and keeps your stuff on your mac.</p>
          <ul className="mt-9 grid gap-6">
            {points.map((p) => (
              <li key={p.title} className="flex gap-4">
                <Tile tint={p.tint}>{p.icon}</Tile>
                <div>
                  <h3 className="text-[17px] font-semibold tracking-[-0.01em]">{p.title}</h3>
                  <p className="mt-1 text-[15px] leading-[1.6] text-ink-2">{p.text}</p>
                </div>
              </li>
            ))}
          </ul>
        </div>
        <PermissionStage />
      </div>
    </section>
  )
}

function PermissionStage() {
  const cards = [
    {
      tint: 'leaf' as const,
      icon: <IconMusic />,
      title: 'Control Spotify',
      text: 'What’s playing, plus play, pause and skip. No Spotify login.',
      status: 'allowed' as const,
    },
    {
      tint: 'sky' as const,
      icon: <IconHand />,
      title: 'Accessibility',
      text: 'Only if you want Kiki to read selected text or type for you.',
      status: 'ask' as const,
    },
    {
      tint: 'rose' as const,
      icon: <IconWave />,
      title: 'Microphone',
      text: 'Pro: hold ⌃space, then talk. Off until you allow it.',
      status: 'optional' as const,
    },
  ]

  return (
    <figure className="relative">
      <div className="absolute -inset-6 -z-10 rounded-[40px] bg-[radial-gradient(60%_60%_at_50%_40%,rgb(255_214_160/0.55),transparent_70%)]" aria-hidden="true" />
      <div className="relative isolate overflow-hidden rounded-[28px] shadow-[0_40px_80px_-30px_rgb(10_30_60/0.45)] sm:rounded-[32px]">
        <Image src="/sky/hero.jpg" alt="" fill sizes="(min-width: 1024px) 600px, 100vw" className="-z-10 object-cover object-[center_28%]" />
        <div className="absolute inset-0 -z-10 bg-[linear-gradient(180deg,rgb(255_255_255/0.2),rgb(20_40_20/0.08))]" />
        <div className="px-4 pb-6 pt-7 sm:px-7 sm:pb-8 sm:pt-8">
          <div className="mx-auto mb-5 flex h-10 max-w-[280px] items-center justify-center gap-2 rounded-full bg-black px-4 text-[13px] font-medium text-white shadow-[0_16px_30px_-12px_rgb(10_20_40/0.65)]">
            <span className="grid size-5 place-items-center rounded-full bg-white/12">
              <IconLock className="size-3" />
            </span>
            kiki asks first
          </div>
          <ul className="grid gap-2.5">
            {cards.map((c) => (
              <li key={c.title} className="flex items-start gap-3 rounded-[22px] bg-white/92 px-3.5 py-3.5 shadow-[0_18px_40px_-22px_rgb(20_40_70/0.45)] ring-1 ring-white backdrop-blur-md sm:px-4">
                <Tile tint={c.tint} size="sm">{c.icon}</Tile>
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <p className="text-[15px] font-semibold tracking-[-0.015em] text-ink">{c.title}</p>
                    {c.status === 'allowed' ? (
                      <span className="inline-flex items-center gap-1 rounded-full bg-leaf/15 px-2 py-0.5 text-[11.5px] font-semibold text-leaf">
                        <IconCheck className="size-3" /> allowed
                      </span>
                    ) : c.status === 'ask' ? (
                      <span className="rounded-full bg-ink px-2.5 py-0.5 text-[11.5px] font-semibold text-white">allow</span>
                    ) : (
                      <span className="rounded-full bg-wash px-2 py-0.5 text-[11.5px] font-semibold text-ink-2">optional</span>
                    )}
                  </div>
                  <p className="mt-1 text-[13px] leading-[1.45] text-ink-2">{c.text}</p>
                </div>
              </li>
            ))}
          </ul>
          <p className="mx-auto mt-4 w-fit rounded-full bg-black/45 px-3.5 py-1.5 text-center text-[12.5px] text-white text-balance backdrop-blur-md">then macOS shows its own prompt. skip any you don’t want.</p>
        </div>
      </div>
      <figcaption className="mt-3 text-center text-[13px] text-ink-3">each permission is a card. allow it, then macOS asks too.</figcaption>
    </figure>
  )
}

export function How() {
  const steps = [
    { n: '01', title: 'download it', text: 'a normal mac app from heykiki.lol. drag it to applications. no account. then pick basic or pro for a key.' },
    { n: '02', title: 'pick what shows', text: 'music, timers, battery, downloads, calendar… switch on only what you want.' },
    { n: '03', title: 'allow what you like', text: 'kiki asks for each permission with a reason. skip any of them.' },
    { n: '04', title: 'hover the notch', text: 'paste your basic or pro key in the welcome tour, and the notch appears right away. with pro, hold ⌃space and talk.' },
  ]
  return (
    <section className="wrap pb-24 sm:pb-32" aria-labelledby="how-title">
      <h2 id="how-title" className="max-w-[720px] text-[clamp(34px,4.4vw,52px)] font-medium leading-[1.04] tracking-[-0.045em]">
        from download to your notch in about a minute.
      </h2>
      <ol className="mt-10 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        {steps.map((s) => (
          <li key={s.n} className="rounded-[22px] border border-line bg-white p-6">
            <span className="font-mono text-[12px] font-medium text-sun">{s.n}</span>
            <h3 className="mt-3 text-[18px] font-semibold tracking-[-0.02em]">{s.title}</h3>
            <p className="mt-2 text-[14.5px] leading-[1.6] text-ink-2">{s.text}</p>
          </li>
        ))}
      </ol>
    </section>
  )
}
