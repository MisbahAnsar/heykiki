'use client'

import { useState } from 'react'
import Image from 'next/image'
import { IconCheck, IconMinus } from './Icons'
import { SmartLink } from './SmartLink'
import {
  BASIC_CHECKOUT_URL,
  BASIC_PRICE,
  BASIC_YEARLY_CHECKOUT_URL,
  BASIC_YEARLY_PRICE,
  PRO_CHECKOUT_URL,
  PRO_PRICE,
  PRO_YEARLY_CHECKOUT_URL,
  PRO_YEARLY_PRICE,
} from '@/lib/site'

type Row = [string, boolean]

const basic: Row[] = [
  ['command panel', true],
  ['typed chat', true],
  ['smart actions', true],
  ['spotify & apple music', true],
  ['timers', true],
  ['notes & reminders', true],
  ['browser tabs', true],
  ['ask about your screen or selected text', true],
  ['daily AI limits', true],
  ['voice in & out', false],
]
const pro: Row[] = [
  ['everything in basic', true],
  ['voice in & out', true],
  ['voice choice', true],
  ['spoken alerts', true],
  ['much higher chat & screen limits', true],
  ['open apps & sites, type, send (asks first) & run shortcuts', true],
  ['rewrite, translate & draft replies', true],
  ['rules: say it once, it keeps working', true],
  ['morning brief & daily recap', true],
  ['clipboard memory, deep work & wind down', true],
]

function Card({ name, blurb, price, unit, image, cta, href, track, rows, featured = false, note }: {
  track: string; name: string; blurb: string; price: string; unit: string; image: string; cta: React.ReactNode; href: string; rows: Row[]; featured?: boolean; note?: string
}) {
  return (
    <article className={`flex flex-col rounded-[26px] p-2 ${featured ? 'bg-ink text-white' : 'bg-wash'}`}>
      <div className="relative h-[130px] overflow-hidden rounded-[20px]">
        <Image src={image} alt="" fill sizes="(min-width: 768px) 520px, 100vw" className="object-cover" />
        {featured && <span className="absolute right-3 top-3 rounded-full bg-white/85 px-2.5 py-1 font-mono text-[11px] font-semibold text-ink backdrop-blur">kiki talks back</span>}
      </div>
      <div className="flex flex-1 flex-col px-5 pb-5 pt-6">
        <h3 className="text-[22px] font-semibold tracking-[-0.02em]">{name}</h3>
        <p className={`mt-1 text-[15px] ${featured ? 'text-white/70' : 'text-ink-2'}`}>{blurb}</p>
        <p className="mt-6 flex items-baseline gap-2">
          <span className="text-[46px] font-medium leading-none tracking-[-0.04em]">{price}</span>
          <span className={`text-[14px] ${featured ? 'text-white/70' : 'text-ink-2'}`}>{unit}</span>
        </p>
        <SmartLink
          href={href}
          data-track={track}
          className={`mt-6 inline-flex h-11 items-center justify-center gap-2 rounded-full text-[15px] font-medium transition ${
            featured ? 'bg-white text-ink hover:bg-white/90' : 'bg-white text-ink shadow-[0_1px_2px_rgb(0_0_0/0.06)] hover:bg-[#fafaf8]'
          }`}
        >
          {cta}
        </SmartLink>
        {note ? (
          <p className={`mt-3 text-[13px] leading-[1.5] ${featured ? 'text-white/70' : 'text-ink-2'}`}>{note}</p>
        ) : null}
        <ul className="mt-6 grid gap-2.5 text-[14.5px]">
          {rows.map(([label, on]) => (
            <li key={label} className={`flex items-center gap-2.5 ${on ? '' : featured ? 'text-white/45' : 'text-ink-3'}`}>
              {on ? <IconCheck className={`size-4 ${featured ? 'text-[#ffb067]' : 'text-leaf'}`} /> : <IconMinus className="size-4" />}
              {label}
            </li>
          ))}
        </ul>
      </div>
    </article>
  )
}

export function Pricing() {
  const [yearly, setYearly] = useState(false)
  const basicHref = yearly ? BASIC_YEARLY_CHECKOUT_URL : BASIC_CHECKOUT_URL
  const proHref = yearly ? PRO_YEARLY_CHECKOUT_URL : PRO_CHECKOUT_URL

  return (
    <section id="pricing" data-track-section="pricing" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="pricing-title">
      <div className="grid gap-6 md:grid-cols-2 md:items-end">
        <h2 id="pricing-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">
          basic for the day. pro when you want kiki to talk.
        </h2>
        <p className="max-w-[420px] text-[17px] leading-[1.6] text-ink-2 md:justify-self-end">two paid plans, no tricks. a license key you paste into heykiki - no account needed. pro includes a 7-day trial.</p>
      </div>
      <div className="mt-10 flex justify-center">
        <div className="inline-flex rounded-full bg-wash p-1" role="group" aria-label="billing period">
          <button
            type="button"
            aria-pressed={!yearly}
            data-track="pricing:monthly"
            onClick={() => setYearly(false)}
            className={`h-9 rounded-full px-4 text-[14px] font-medium transition ${yearly ? 'text-ink-2 hover:text-ink' : 'bg-white text-ink shadow-[0_1px_2px_rgb(0_0_0/0.06)]'}`}
          >
            monthly
          </button>
          <button
            type="button"
            aria-pressed={yearly}
            data-track="pricing:yearly"
            onClick={() => setYearly(true)}
            className={`h-9 rounded-full px-4 text-[14px] font-medium transition ${yearly ? 'bg-white text-ink shadow-[0_1px_2px_rgb(0_0_0/0.06)]' : 'text-ink-2 hover:text-ink'}`}
          >
            yearly
          </button>
        </div>
      </div>
      <div className="mx-auto mt-8 grid max-w-[920px] gap-4 md:grid-cols-2">
        <Card
          name="basic"
          blurb="the command panel, chat and the rest of the day."
          price={`$${yearly ? BASIC_YEARLY_PRICE : BASIC_PRICE}`}
          unit={yearly ? 'a year · billed yearly' : 'a month'}
          image="/sky/strip-meadow.jpg"
          href={basicHref}
          track={yearly ? 'checkout:pricing-basic-yearly' : 'checkout:pricing-basic'}
          cta="get basic"
          note="license key by email. paste it in the welcome tour or heykiki › settings. no voice."
          rows={basic}
        />
        <Card
          name="pro"
          blurb="everything in basic, plus kiki’s voice."
          price={`$${yearly ? PRO_YEARLY_PRICE : PRO_PRICE}`}
          unit={yearly ? 'a year · after a 7-day free trial' : 'a month · after a 7-day free trial'}
          image="/sky/strip-gold.jpg"
          href={proHref}
          track={yearly ? 'checkout:pricing-pro-yearly' : 'checkout:pricing'}
          cta="get pro"
          note="7-day free trial. card required, you won’t be charged until day 8. cancel anytime before then."
          rows={pro}
          featured
        />
      </div>
      <p className="mx-auto mt-6 max-w-[620px] text-center text-[13.5px] leading-[1.6] text-ink-3">
        checkout by Dodo Payments (cards, UPI and more). your license key arrives by email - paste it in HeyKiki › Settings. basic is ${BASIC_PRICE} a month or ${BASIC_YEARLY_PRICE} a year. pro is ${PRO_PRICE} a month or ${PRO_YEARLY_PRICE} a year, GST included. checkout may show it in your local currency.
      </p>
    </section>
  )
}
