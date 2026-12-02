import Image from 'next/image'
import { Tile } from './Tile'
import { IconHand, IconLaptop, IconLock, IconKey } from './Icons'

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
        <figure className="relative">
          <div className="absolute -inset-6 -z-10 rounded-[40px] bg-[radial-gradient(60%_60%_at_50%_40%,rgb(255_214_160/0.55),transparent_70%)]" aria-hidden="true" />
          <Image
            src="/shots/onboarding-permissions.webp"
            width={1520}
            height={1336}
            alt="HeyKiki's welcome tour: 'Kiki asks first' with a card per permission, its status and an Allow button"
            className="h-auto w-full rounded-[18px] shadow-[0_40px_80px_-30px_rgb(10_30_60/0.45)]"
            sizes="(min-width: 1024px) 600px, 100vw"
          />
          <figcaption className="mt-3 text-center text-[13px] text-ink-3">the real welcome tour. tap allow and macOS shows its own prompt.</figcaption>
        </figure>
      </div>
    </section>
  )
}

export function How() {
  const steps = [
    { n: '01', title: 'download it', text: 'a normal mac app from heykiki.lol. drag it to applications. no account, no card.' },
    { n: '02', title: 'pick what shows', text: 'music, timers, battery, downloads, calendar… switch on only what you want.' },
    { n: '03', title: 'allow what you like', text: 'kiki asks for each permission with a reason. skip any of them.' },
    { n: '04', title: 'hover the notch', text: 'hover it, or hold ⌃space and talk. going pro later? paste your license key in settings.' },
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
