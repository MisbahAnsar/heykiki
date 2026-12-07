import Image from 'next/image'
import { AppleLogo, IconCheck, IconMinus } from './Icons'
import { SmartLink } from './SmartLink'
import { DOWNLOAD_REQUIREMENTS, DOWNLOAD_URL, PRO_CHECKOUT_URL, PRO_PRICE } from '@/lib/site'

type Row = [string, boolean]

const free: Row[] = [
  ['the island, with kiki in the closed notch', true],
  ['music, timers, battery, downloads & clipboard', true],
  ['calendar with join button, bluetooth & volume', true],
  ['talk with ⌃space or “hey kiki” (beta)', true],
  ['songs, volume & timers by voice', true],
  ['ask questions, explain text, summarize a folder', true],
  ['claude code alerts & approvals', true],
  ['kiki’s voice, 5,000 characters a month', true],
  ['rules, app control & rewriting', false],
]
const pro: Row[] = [
  ['everything in free', true],
  ['kiki’s voice with no monthly limit', true],
  ['open apps & sites, type, send (asks first) & run shortcuts', true],
  ['rewrite, translate & draft replies', true],
  ['rules: say it once, it keeps working', true],
  ['spoken alerts, morning brief & daily recap', true],
  ['reminders & notes by voice', true],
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
  return (
    <section id="pricing" data-track-section="pricing" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="pricing-title">
      <div className="grid gap-6 md:grid-cols-2 md:items-end">
        <h2 id="pricing-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">
          start free. go pro when you want kiki to do more.
        </h2>
        <p className="max-w-[420px] text-[17px] leading-[1.6] text-ink-2 md:justify-self-end">two plans, no tricks. the notch is free forever. pro is a license key you paste into heykiki - no account needed.</p>
      </div>
      <div className="mx-auto mt-12 grid max-w-[920px] gap-4 md:grid-cols-2">
        <Card
          name="free"
          blurb="the notch, on your mac."
          price="$0"
          unit="forever. no card, no account."
          image="/sky/strip-meadow.jpg"
          href={DOWNLOAD_URL}
          track="download:pricing"
          cta={<><AppleLogo className="size-4" /> download free</>}
          note={DOWNLOAD_REQUIREMENTS}
          rows={free}
        />
        <Card
          name="pro"
          blurb="kiki runs your apps, rules and day."
          price={`$${PRO_PRICE}`}
          unit="a month · after a 7-day free trial"
          image="/sky/strip-gold.jpg"
          href={PRO_CHECKOUT_URL}
          track="checkout:pricing"
          cta="get pro"
          note="7-day free trial. card required, you won’t be charged until day 8. cancel anytime before then."
          rows={pro}
          featured
        />
      </div>
      <p className="mx-auto mt-6 max-w-[620px] text-center text-[13.5px] leading-[1.6] text-ink-3">
        checkout by Dodo Payments (cards, UPI and more). your license key arrives by email - paste it in HeyKiki › Settings and pro unlocks. price: $9.99 a month, GST included. checkout may show it in your local currency.
      </p>
    </section>
  )
}
