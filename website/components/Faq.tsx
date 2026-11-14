import { IconChevron } from './Icons'
import { CONTACT_EMAIL } from '@/lib/site'

const faqs: [string, string][] = [
  ['is heykiki on the App Store?', 'no. you download it straight from heykiki.lol as a signed, notarized mac app. the App Store sandbox would block the things that make the island useful, like controlling spotify.'],
  ['which macs does it work on?', 'macOS 14 Sonoma or later. it’s made for MacBooks with a notch; on other displays it floats as a small island under the menu bar.'],
  ['do i need an account?', 'no. the free app needs no account or card. pro is just a license key you paste into settings.'],
  ['what does kiki do with my data?', 'everything runs on your mac by default. heykiki asks before each macOS permission, skips passwords and api keys on your clipboard, and only uses cloud voice if you switch it on.'],
  ['will it slow my mac down?', 'no. it’s a native app that sleeps until something happens — a song changes, a file finishes, a meeting is close.'],
  ['does it need browser extensions or my spotify login?', 'neither. it reads what the spotify app or your open.spotify.com tab already shows, using macOS’s own permissions.'],
  ['how does the pro license work?', 'pay on heykiki.lol, get a license key by email, paste it into heykiki › settings. it checks the key now and then, so you can cancel anytime from the receipt email.'],
]

export function Faq() {
  return (
    <section id="faq" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="faq-title">
      <div className="grid gap-10 lg:grid-cols-[0.8fr_1.2fr]">
        <div>
          <h2 id="faq-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">questions.</h2>
          <p className="mt-4 text-[16px] text-ink-2">
            stuck on something else? write to{' '}
            <a className="font-medium text-ink underline decoration-line underline-offset-4 hover:decoration-ink" href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
          </p>
        </div>
        <div className="divide-y divide-line border-y border-line">
          {faqs.map(([q, a]) => (
            <details key={q} className="group py-1">
              <summary className="flex cursor-pointer list-none items-center justify-between gap-6 rounded-lg py-4 text-[17px] font-medium tracking-[-0.01em] [&::-webkit-details-marker]:hidden">
                {q}
                <IconChevron className="size-4 shrink-0 text-ink-3 transition group-open:rotate-180" />
              </summary>
              <p className="pb-5 pr-8 text-[15.5px] leading-[1.65] text-ink-2">{a}</p>
            </details>
          ))}
        </div>
      </div>
    </section>
  )
}
