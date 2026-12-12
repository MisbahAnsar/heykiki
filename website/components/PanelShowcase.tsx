'use client'

import { useRef, useState } from 'react'
import { IconGrid, IconMusic, IconNote, IconSparkle, IconTimer } from './Icons'
import { NotchVideoCard } from './NotchVideoCard'

/** One clip walks through the panel's five tabs; `at` is where each begins in /island/videos/panel.*, in seconds. */
const tabs = [
  { id: 'commands', at: 0, title: 'commands', text: 'search the web, open apps, save a note.', icon: <IconGrid className="size-[18px]" /> },
  { id: 'music', at: 1.9, title: 'music', text: 'the song playing, with its controls.', icon: <IconMusic className="size-[18px]" /> },
  { id: 'timer', at: 3.9, title: 'timer', text: '5, 15, 25 or 50 minutes, or your own.', icon: <IconTimer className="size-[18px]" /> },
  { id: 'saved', at: 6.1, title: 'saved', text: 'your notes and reminders, ready to copy.', icon: <IconNote className="size-[18px]" /> },
  { id: 'ask', at: 7.9, title: 'ask', text: 'type a question, read the answer right there.', icon: <IconSparkle className="size-[18px]" /> },
]
/** The end of the clip is the first tab again. */
const loopsBackAt = 11.4

export function PanelShowcase() {
  const video = useRef<HTMLVideoElement>(null)
  const [active, setActive] = useState(0)

  const follow = (t: number) => {
    let i = tabs.length - 1
    while (i > 0 && t < tabs[i].at) i--
    setActive(t >= loopsBackAt ? 0 : i)
  }
  const show = (i: number) => {
    setActive(i)
    const v = video.current
    if (!v) return // reduced motion: the still picture changes instead
    // a little past the switch, so the tab is already drawn
    v.currentTime = i === 0 ? 0 : tabs[i].at + 0.35
    v.play().catch(() => {})
  }

  return (
    <article className="mt-12 rounded-[26px] bg-wash p-6 sm:p-7 lg:grid lg:grid-cols-[minmax(0,320px)_minmax(0,1fr)] lg:grid-rows-[auto_1fr] lg:gap-x-8">
      <div>
        <h3 className="text-[26px] font-semibold leading-[1.1] tracking-[-0.03em] sm:text-[30px]">one click. it all opens.</h3>
        <p className="mt-3 max-w-[460px] text-[15.5px] leading-[1.6] text-ink-2">click the notch and a panel drops down with everything in one place. pick a tab to look around.</p>
      </div>
      <NotchVideoCard
        name="panel"
        still={active ? `panel-${tabs[active].id}` : undefined}
        videoRef={video}
        onTimeUpdate={follow}
        width={1600}
        height={800}
        label={`The panel that opens from the notch, showing its ${tabs[active].title} tab`}
        className="-mx-3 mt-6 aspect-[7/5] sm:aspect-[16/10] lg:col-start-2 lg:row-span-2 lg:row-start-1 lg:mx-0 lg:mt-0 lg:self-center"
      />
      <div role="group" aria-label="panel tabs" className="mt-4 flex flex-wrap gap-2 lg:mt-6 lg:flex-col lg:flex-nowrap lg:gap-1 lg:self-end">
        {tabs.map((tab, i) => (
          <button
            key={tab.id}
            type="button"
            aria-pressed={active === i}
            onClick={() => show(i)}
            className={`flex items-center gap-2 rounded-full px-3.5 py-2 text-left transition lg:gap-3 lg:rounded-[16px] lg:px-3 lg:py-2.5 ${active === i ? 'bg-ink text-white lg:bg-white lg:text-ink lg:shadow-[0_1px_2px_rgb(0_0_0/0.06)]' : 'bg-white text-ink-2 hover:text-ink lg:bg-transparent lg:hover:bg-white/60'}`}
          >
            <span className={`lg:grid lg:size-9 lg:shrink-0 lg:place-items-center lg:rounded-[11px] ${active === i ? 'lg:bg-[#ff7d1f] lg:text-white' : 'lg:bg-white lg:text-ink'}`}>{tab.icon}</span>
            <span>
              <span className="block text-[14.5px] font-semibold tracking-[-0.01em]">{tab.title}</span>
              <span className="hidden text-[13px] leading-[1.4] text-ink-3 lg:block">{tab.text}</span>
            </span>
          </button>
        ))}
      </div>
    </article>
  )
}
