'use client'

import { useState, type ReactNode } from 'react'
import { IconChevron } from './Icons'

/** How long an answer takes to open or close, in ms (matches the duration classes below). */
const DURATION = 300

/**
 * The answer closing above would drag the clicked question up, so keep it where it was until the two are done.
 * Any scrolling by the reader wins at once.
 */
function holdInPlace(el: HTMLElement) {
  const top = el.getBoundingClientRect().top
  const until = performance.now() + DURATION + 100
  const inputs = ['wheel', 'touchstart', 'keydown', 'mousedown'] as const
  let stopped = false
  const stop = () => {
    stopped = true
    inputs.forEach((e) => window.removeEventListener(e, stop))
  }
  inputs.forEach((e) => window.addEventListener(e, stop, { passive: true }))
  const step = () => {
    if (stopped) return
    const drift = el.getBoundingClientRect().top - top
    if (Math.abs(drift) >= 1) window.scrollBy({ top: drift, behavior: 'instant' })
    if (performance.now() < until) requestAnimationFrame(step)
    else stop()
  }
  requestAnimationFrame(step)
}

/** Questions that open one at a time. */
export function FaqList({ items }: { items: { id: string; question: string; answer: ReactNode }[] }) {
  const [open, setOpen] = useState<string | null>(null)
  const openIndex = items.findIndex((item) => item.id === open)

  return (
    <div className="divide-y divide-line border-y border-line">
      {items.map(({ id, question, answer }, i) => {
        const isOpen = open === id
        return (
          <div key={id} className="py-1">
            <h3>
              <button
                type="button"
                id={`faq-q-${id}`}
                data-track={`faq:${id}`}
                aria-expanded={isOpen}
                aria-controls={`faq-a-${id}`}
                onClick={(e) => {
                  if (openIndex >= 0 && openIndex < i) holdInPlace(e.currentTarget)
                  setOpen(isOpen ? null : id)
                }}
                className="flex w-full items-center justify-between gap-6 rounded-lg py-4 text-left text-[17px] font-medium tracking-[-0.01em]"
              >
                {question}
                <IconChevron className={`size-4 shrink-0 text-ink-3 transition-transform duration-300 ${isOpen ? 'rotate-180' : ''}`} />
              </button>
            </h3>
            {/* 0fr → 1fr animates to the answer's own height; the text stays in the page for search engines */}
            <div
              id={`faq-a-${id}`}
              role="region"
              aria-labelledby={`faq-q-${id}`}
              inert={!isOpen}
              className={`grid transition-[grid-template-rows,opacity] duration-300 ease-out ${isOpen ? 'grid-rows-[1fr] opacity-100' : 'grid-rows-[0fr] opacity-0'}`}
            >
              <div className="min-h-0 overflow-hidden">
                <p className="pb-5 pr-8 text-[15.5px] leading-[1.65] text-ink-2">{answer}</p>
              </div>
            </div>
          </div>
        )
      })}
    </div>
  )
}
