import Image from 'next/image'
import { AppIcon, type AppIconName } from './AppIcon'
import { GhostTile } from './GhostMark'

const items: { icon: AppIconName; title: string; text: string }[] = [
  { icon: 'apple-calendar', title: 'morning brief & recap', text: 'open your laptop and kiki gives you the day in 20 seconds: meetings, timers, what’s waiting.' },
  { icon: 'notifications', title: 'never miss a thing', text: 'a quiet word in your ear before the meeting, the deadline or the reminder you set.' },
  { icon: 'shortcuts', title: 'say a rule once', text: '“when my battery hits 30%, tell me to plug in.” she repeats it back, you approve, and it keeps working.' },
  { icon: 'finder', title: 'runs your apps', text: '“open github on brave”, “open spotify and notes”, “run my morning shortcut”. open sites reuse the tab you already have.' },
  { icon: 'textedit', title: 'writes with you', text: 'select text and say “make this polite” or “make this shorter”. she can type it for you, and asks before sending. she speaks English only.' },
  { icon: 'focus', title: 'deep work & wind down', text: '“start deep work” begins a 50-minute focus block and keeps everything but meetings quiet.' },
  { icon: 'spotlight', title: 'clipboard memory', text: '“what did i copy before lunch?” kiki finds it. it stays on your mac.' },
  { icon: 'reminders', title: 'quick capture', text: '“remind me to call ammi at 7.” filed to reminders or notes in one breath.' },
]

export function Kiki() {
  return (
    <section id="kiki" data-track-section="kiki" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="kiki-title">
      <div className="relative isolate overflow-hidden rounded-[30px] px-4 py-14 sm:px-10 sm:py-20">
        <Image src="/sky/scene.jpg" alt="" fill sizes="(min-width: 1160px) 1112px, 100vw" className="-z-10 object-cover object-bottom" />
        <div className="absolute inset-0 -z-10 bg-[radial-gradient(60%_70%_at_85%_0%,rgb(255_222_160/0.8),transparent_70%)]" />
        <div className="glass mx-auto max-w-[880px] rounded-[26px] p-6 sm:p-10">
          <div className="flex flex-wrap items-center gap-3">
            <GhostTile className="size-11" />
            <span className="rounded-full bg-gradient-to-r from-[#ff9a2e] to-[#ff5c5c] px-2.5 py-1 font-mono text-[11px] font-semibold uppercase tracking-wider text-white">pro</span>
          </div>
          <h2 id="kiki-title" className="mt-5 text-[clamp(34px,4.6vw,54px)] font-medium leading-[1.02] tracking-[-0.045em]">
            kiki talks back. <span className="font-serif text-[1.08em] italic tracking-[-0.02em] text-ink-2">like a friend who keeps your day.</span>
          </h2>
          <p className="mt-3 max-w-[560px] text-[16.5px] leading-[1.6] text-ink-2">with pro, hold ⌃space and just say it. in hands-free mode, a short beep after “hey kiki” means she is listening. kiki does things on your mac, remembers your rules and speaks up only when it should.</p>
          <ul className="mt-8 grid gap-x-8 gap-y-6 sm:grid-cols-2">
            {items.map((it) => (
              <li key={it.title} className="flex gap-3.5">
                <AppIcon name={it.icon} size={38} />
                <div>
                  <h3 className="text-[16px] font-semibold tracking-[-0.01em]">{it.title}</h3>
                  <p className="mt-1 text-[14.5px] leading-[1.55] text-ink-2">{it.text}</p>
                </div>
              </li>
            ))}
          </ul>
          <p className="mt-8 border-t border-ink/10 pt-5 text-[13px] text-ink-3">your speech is turned into text on your mac. to say a reply out loud, only that sentence goes to our voice server.</p>
        </div>
      </div>
    </section>
  )
}
