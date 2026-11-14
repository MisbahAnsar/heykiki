import Image from 'next/image'
import { Tile, type Tint } from './Tile'
import { GhostMark } from './GhostMark'
import { IconBell, IconClipboard, IconMoon, IconNote, IconSunrise, IconWave } from './Icons'

const items: { tint: Tint; icon: React.ReactNode; title: string; text: string }[] = [
  { tint: 'butter', icon: <IconSunrise />, title: 'morning brief', text: 'open your laptop and kiki gives you the day in 20 seconds: meetings, timers, what’s waiting.' },
  { tint: 'coral', icon: <IconBell />, title: 'never miss a thing', text: 'a quiet word in your ear before the meeting, the deadline or the reminder you set.' },
  { tint: 'grape', icon: <IconMoon />, title: 'deep work & wind down', text: '“focus 50 minutes” sets the timer, the music and the quiet. one sentence.' },
  { tint: 'sky', icon: <IconClipboard />, title: 'clipboard memory', text: '“what did i copy before lunch?” kiki finds it. it stays on your mac.' },
  { tint: 'leaf', icon: <IconNote />, title: 'quick capture', text: '“remind me to call ammi at 7.” filed to reminders or notes in one breath.' },
  { tint: 'rose', icon: <IconWave />, title: 'a voice you like', text: 'warm and instant, not a robot. interrupt it anytime, pick the voice you want.' },
]

export function Kiki() {
  return (
    <section id="kiki" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="kiki-title">
      <div className="relative isolate overflow-hidden rounded-[30px] px-4 py-14 sm:px-10 sm:py-20">
        <Image src="/sky/scene.jpg" alt="" fill sizes="(min-width: 1160px) 1112px, 100vw" className="-z-10 object-cover object-bottom" />
        <div className="absolute inset-0 -z-10 bg-[radial-gradient(60%_70%_at_85%_0%,rgb(255_222_160/0.8),transparent_70%)]" />
        <div className="glass mx-auto max-w-[880px] rounded-[26px] p-6 sm:p-10">
          <div className="flex flex-wrap items-center gap-3">
            <span className="inline-grid size-11 place-items-center rounded-[14px] bg-ink"><GhostMark className="w-7 text-white" eyes="#131316" /></span>
            <span className="rounded-full bg-gradient-to-r from-[#ff9a2e] to-[#ff5c5c] px-2.5 py-1 font-mono text-[11px] font-semibold uppercase tracking-wider text-white">pro</span>
          </div>
          <h2 id="kiki-title" className="mt-5 text-[clamp(34px,4.6vw,54px)] font-medium leading-[1.02] tracking-[-0.045em]">
            kiki talks back. <span className="font-serif text-[1.08em] italic tracking-[-0.02em] text-ink-2">like a friend who keeps your day.</span>
          </h2>
          <p className="mt-3 max-w-[560px] text-[16.5px] leading-[1.6] text-ink-2">hold ⌃⌥space and just say it. kiki notices what matters on your mac and speaks up only when it should.</p>
          <ul className="mt-8 grid gap-x-8 gap-y-6 sm:grid-cols-2">
            {items.map((it) => (
              <li key={it.title} className="flex gap-3.5">
                <Tile tint={it.tint} size="sm">{it.icon}</Tile>
                <div>
                  <h3 className="text-[16px] font-semibold tracking-[-0.01em]">{it.title}</h3>
                  <p className="mt-1 text-[14.5px] leading-[1.55] text-ink-2">{it.text}</p>
                </div>
              </li>
            ))}
          </ul>
          <p className="mt-8 border-t border-ink/10 pt-5 text-[13px] text-ink-3">voice is opt-in. on-device by default — cloud voice only when you turn it on. some pro features are rolling out through launch.</p>
        </div>
      </div>
    </section>
  )
}
