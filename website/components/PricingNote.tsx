import { IconCard, IconKey, IconTag } from './Icons'
import { Tile } from './Tile'
import { BASIC_PRICE, BASIC_YEARLY_PRICE, PRO_PRICE, PRO_YEARLY_PRICE } from '@/lib/site'

const notes = [
  { tint: 'sun' as const, icon: <IconKey />, title: 'your key comes by email', text: 'paste it in the welcome tour when you first open heykiki.' },
  { tint: 'sky' as const, icon: <IconCard />, title: 'checkout by Dodo Payments', text: 'cards, UPI and more. it may show your local currency.' },
  { tint: 'leaf' as const, icon: <IconTag />, title: 'prices include GST', text: `basic is $${BASIC_PRICE} a month or $${BASIC_YEARLY_PRICE} a year. pro is $${PRO_PRICE} a month or $${PRO_YEARLY_PRICE} a year.` },
]

/** How buying works, under the two plan cards. */
export function PricingNote() {
  return (
    <ul className="mx-auto mt-4 grid max-w-[920px] gap-6 rounded-[26px] bg-wash p-6 sm:p-7 md:grid-cols-3">
      {notes.map((n) => (
        <li key={n.title} className="flex gap-3.5 md:flex-col md:gap-3">
          <Tile tint={n.tint} size="sm">{n.icon}</Tile>
          <div>
            <p className="text-[15px] font-semibold tracking-[-0.01em] text-ink">{n.title}</p>
            <p className="mt-1 text-[13.5px] leading-[1.55] text-ink-2">{n.text}</p>
          </div>
        </li>
      ))}
    </ul>
  )
}
