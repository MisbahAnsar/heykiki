import type { ReactNode } from 'react'
import { IconChevron } from './Icons'
import { CONTACT_EMAIL } from '@/lib/site'
import { DEFAULT_LIMITS } from '@/lib/limits'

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
  ['account', 'do i need an account?', 'no. the mac app never asks you to sign in. basic and pro are license keys you paste into the welcome tour. the island stays hidden until a key is active, and shows up as soon as you paste one - no restart. starting the pro trial at checkout does need a card. google on this website is optional and only for your heykiki.lol account.'],
  ['notch-free', 'is the notch free?', 'the download is free. the island (music, timers, battery, downloads, meetings…) shows after you paste a basic or pro license key. without a key, kiki stays out of the notch.'],
  ['data', 'what does kiki do with my data?', 'music, timers, calendar, clipboard and the rest of the island stay on your mac. speech-to-text is on your mac too. a question kiki can’t handle on your mac goes to our server to be answered; if it’s about your screen or selected text, one picture or that text goes with it, only when you ask, and screenshots are never stored. when kiki speaks in her natural voice (pro), the sentence she is about to say goes to our voice server. heykiki asks before each macOS permission and skips passwords and api keys on your clipboard. see the privacy page for details.'],
  ['say', 'what can i say to kiki?', 'with basic, type in the command panel: pause the music, set a timer, ask a question. with pro you can also talk: hold ⌃space and try “pause the music”, “volume 20%”, “open github on brave”, “make this more polite”, “remind me to call sam at 5” or “when my airpods connect, play music”. voice in and out is pro. on basic, a pro-only request shows a “see pro” card instead of an error. kiki can also ask you things, like “what would you like to hear?” when you say “play another song”, and she waits about 8 seconds for your answer. say “hey kiki” (or “hey kg”) to cut in while she’s talking or working. settings › ask kiki lists examples.'],
  ['microphone', 'is the microphone always on?', 'no, and talking is a pro feature. by default kiki listens only while you hold ⌃space or after you tap the mic. hands-free “hey kiki” is off until you switch it on; then the microphone stays open (macOS shows its orange dot), sound is processed on your mac and nothing is recorded. it’s in beta, so you may sometimes need to say it again. the command panel’s commands tab also works from the keyboard: arrow keys to pick, return to run.'],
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
      <SponsorLink href="https://cartesia.ai/" track="external:cartesia">Cartesia</SponsorLink>
      . answers and rewrites can also use Apple’s on-device model (macOS 26, Apple Intelligence on) or a provider you connect yourself.
    </>,
  ],
  ['extensions', 'does it need browser extensions or my spotify login?', 'neither. it reads the spotify desktop app, or the open.spotify.com tab in brave — not chrome or safari. apple music is the music app on your mac. no logins, no extensions.'],
  ['plans', 'what’s the difference between basic and pro?', `basic is the island plus the command panel, typed chat, smart actions, spotify and apple music, timers, notes, reminders and browser tabs, and questions about your screen or selected text, up to ${DEFAULT_LIMITS.basic.chat.day} chats and ${DEFAULT_LIMITS.basic.vision.day} screen questions a day (${DEFAULT_LIMITS.basic.chat.month.toLocaleString('en-US')} and ${DEFAULT_LIMITS.basic.vision.month} a month). no voice. pro is everything in basic, plus voice in and out, voice choice, spoken alerts, ${DEFAULT_LIMITS.pro.chat.day} chats and ${DEFAULT_LIMITS.pro.vision.day} screen questions a day (${DEFAULT_LIMITS.pro.chat.month.toLocaleString('en-US')} and ${DEFAULT_LIMITS.pro.vision.month} a month), and ${DEFAULT_LIMITS.pro.voice.day.toLocaleString('en-US')} spoken characters a day (${DEFAULT_LIMITS.pro.voice.month.toLocaleString('en-US')} a month). it also opens apps and sites, types and sends (asks first), runs shortcuts, rewrites, rules, morning brief, clipboard memory, and deep work. the 7-day trial is smaller: ${DEFAULT_LIMITS.trial.chat.day} chats, ${DEFAULT_LIMITS.trial.vision.day} screen questions and ${DEFAULT_LIMITS.trial.voice.day.toLocaleString('en-US')} spoken characters a day. nothing from today’s pro is taken away.`],
  ['screen', 'can kiki see my screen all the time?', 'no. kiki takes one picture of the window you’re using only when you ask about it (“what’s this error”, the see screen button, or ⌃⌥S). it goes with your question to be answered and is never stored. it needs macOS screen recording permission; without it kiki answers from text only.'],
  ['license', 'how do the licenses work?', 'pick basic or pro on heykiki.lol, get a license key by email and paste it into the welcome tour (or settings › pro if you’re switching keys). it re-checks the key about once a day. a key works on up to 2 macs. pro includes a 7-day free trial (a card is needed, and you’re charged on day 8 unless you cancel). basic has no trial.'],
  ['trial-card', 'do i need a card for the pro trial?', `yes. a card is needed to start the 7-day pro trial, and the first charge is on day 8 unless you cancel. basic has no trial. cancel through the link in the dodo receipt email, or write to ${CONTACT_EMAIL}.`],
  ['cancel', 'how do i cancel or get a refund?', `email ${CONTACT_EMAIL} from the address you used to buy. we cancel basic or pro for you, and refund payments made in the last 7 days. details are on the refunds page.`],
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
