import type { ReactNode } from 'react'
import { IconChevron } from './Icons'
import { CONTACT_EMAIL } from '@/lib/site'

const linkClass =
  'inline-flex items-center gap-1 font-medium text-ink underline decoration-line underline-offset-4 hover:decoration-ink'

function SponsorLink({
  href,
  track,
  src,
  icon = false,
  children,
}: {
  href: string
  track: string
  src?: string
  icon?: boolean
  children: ReactNode
}) {
  return (
    <a href={href} data-track={track} target="_blank" rel="sponsored noopener" className={linkClass}>
      {icon && src ? (
        // Official marks are tiny favicons; a plain img keeps them aligned with the text.
        // eslint-disable-next-line @next/next/no-img-element
        <img src={src} alt="" width={14} height={14} className="size-[14px] shrink-0 rounded-[3px]" />
      ) : null}
      {children}
    </a>
  )
}

// [stable id for analytics, question, answer]
const faqs: [string, string, ReactNode][] = [
  ['app-store', 'is heykiki on the App Store?', 'no. you download it straight from heykiki.lol, not the App Store. the App Store sandbox would block the things that make the island useful, like controlling spotify.'],
  ['which-macs', 'which macs does it work on?', 'Apple silicon Macs (M1 or later) with macOS 14 Sonoma or later. Intel Macs are not supported. it’s made for MacBooks with a notch; on other displays it floats as a small island under the menu bar. kiki’s answers and rewriting use Apple’s on-device model, which needs macOS 26 with Apple Intelligence turned on (or a model provider you connect yourself).'],
  ['notarized', 'will macOS let me open heykiki?', 'yes. the download is signed and notarized by Apple, so it opens normally. drag heykiki to applications and double-click it. macOS may still ask once whether you want to open an app from the internet - that’s the usual first-launch prompt, not a Gatekeeper block.'],
  ['account', 'do i need an account?', 'no. the mac app needs no account. basic and pro are license keys you paste into settings; starting the pro trial at checkout does need a card.'],
  ['data', 'what does kiki do with my data?', 'the notch runs on your mac, and your speech is turned into text there too. when kiki speaks in her natural voice, only the sentence she is about to say goes to our voice server. heykiki asks before each macOS permission and skips passwords and api keys on your clipboard. see the privacy page for details.'],
  ['say', 'what can i say to kiki?', 'try “pause the music”, “volume 20%”, “set a timer for 25 minutes” or “what’s a mutex?”. with a plan: “open github on brave”, “make this more polite”, “remind me to call sam at 5” or “when my airpods connect, play music”. voice in and out is pro. settings › ask kiki lists examples you can try.'],
  ['microphone', 'is the microphone always on?', 'no. by default kiki listens only while you hold ⌃space or after you tap the mic. hands-free “hey kiki” is off until you switch it on; then the microphone stays open (macOS shows its orange dot), sound is processed on your mac and nothing is recorded. it’s in beta, so you may sometimes need to say it again.'],
  ['slow', 'will it slow my mac down?', 'no. it’s a native app that sleeps until something happens - a song changes, a file finishes, a meeting is close.'],
  [
    'powers',
    'what powers kiki?',
    <>
      kiki works thanks to{' '}
      <SponsorLink href="https://free.ai/" track="external:free-ai" src="/sponsors/free-ai.svg" icon>
        Free.ai
      </SponsorLink>{' '}
      and{' '}
      <SponsorLink href="https://cartesia.ai/" track="external:cartesia" src="/sponsors/cartesia.svg" icon>
        Cartesia
      </SponsorLink>
      . AI tools provided by{' '}
      <SponsorLink href="https://free.ai/" track="external:free-ai">Free.ai</SponsorLink>, and kiki’s voice runs on{' '}
      <SponsorLink href="https://cartesia.ai/" track="external:cartesia">Cartesia</SponsorLink>.
    </>,
  ],
  ['extensions', 'does it need browser extensions or my spotify login?', 'neither. it reads what the spotify app, or the open.spotify.com tab in brave, already shows, using macOS’s own permissions.'],
  ['plans', 'what’s the difference between basic and pro?', 'basic is the command panel, typed chat, smart actions, music, timers, notes, reminders and browser tabs, with a daily AI cap. no voice. pro is everything in basic plus voice in and out, voice choice, spoken alerts and a higher AI cap. nothing from today’s pro is taken away.'],
  ['license', 'how do the licenses work?', 'pick basic or pro on heykiki.lol, get a license key by email and paste it into heykiki › settings. it re-checks the key about once a day. a key works on up to 2 macs. pro includes a 7-day free trial (a card is needed, and you’re charged on day 8 unless you cancel).'],
  ['trial-card', 'do i need a card for the pro trial?', `yes. a card is needed to start the 7-day pro trial, and the first charge is on day 8 unless you cancel. basic has no trial. cancel through the link in the dodo receipt email, or write to ${CONTACT_EMAIL}.`],
  ['cancel', 'how do i cancel or get a refund?', `email ${CONTACT_EMAIL} from the address you used to buy. we cancel it for you, and refund payments made in the last 7 days. details are on the refunds page.`],
]

export function Faq() {
  return (
    <section id="faq" data-track-section="faq" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="faq-title">
      <div className="grid gap-10 lg:grid-cols-[0.8fr_1.2fr]">
        <div>
          <h2 id="faq-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">questions.</h2>
          <p className="mt-4 text-[16px] text-ink-2">
            stuck on something else? write to{' '}
            <a data-track="contact:faq" className="font-medium text-ink underline decoration-line underline-offset-4 hover:decoration-ink" href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
          </p>
        </div>
        <div className="divide-y divide-line border-y border-line">
          {faqs.map(([id, q, a]) => (
            <details key={id} className="group py-1">
              <summary data-track={`faq:${id}`} className="flex cursor-pointer list-none items-center justify-between gap-6 rounded-lg py-4 text-[17px] font-medium tracking-[-0.01em] [&::-webkit-details-marker]:hidden">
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
