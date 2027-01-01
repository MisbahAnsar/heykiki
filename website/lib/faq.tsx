import type { ReactNode } from 'react'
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

const n = (v: number) => v.toLocaleString('en-US')

export type FaqItem = {
  id: string
  question: string
  answer: ReactNode
  /** Plain text for FAQPage JSON-LD. Must match the visible answer. */
  text: string
}

const POWERS_TEXT =
  'kiki works thanks to OpenAI and Cartesia. answers from our server come from OpenAI, and kiki’s voice runs on Cartesia. simple requests run on Apple’s on-device model on macOS 26 or later with Apple silicon and Apple Intelligence turned on. on older Macs everything uses the cloud and counts toward your limits.'

/** Homepage FAQ. Keep this list and wording stable so the homepage stays visually the same. */
export const HOME_FAQS: FaqItem[] = [
  { id: 'app-store', question: 'is heykiki on the App Store?', text: 'no. you download it straight from heykiki.lol, not the App Store. the App Store sandbox would block the things that make the island useful, like controlling spotify.', answer: 'no. you download it straight from heykiki.lol, not the App Store. the App Store sandbox would block the things that make the island useful, like controlling spotify.' },
  { id: 'which-macs', question: 'which macs does it work on?', text: 'Apple silicon Macs (M1 or later) with macOS 14 Sonoma or later. Intel Macs are not supported. it’s made for MacBooks with a notch; on other displays it floats as a small island under the menu bar. on macOS 26 or later with Apple Intelligence turned on, simple requests run on Apple’s on-device model and don’t count toward any limit. on older Macs those use the cloud and count toward your daily and monthly limits. rewriting and drafting replies need the on-device model (or a model provider you connect yourself).', answer: 'Apple silicon Macs (M1 or later) with macOS 14 Sonoma or later. Intel Macs are not supported. it’s made for MacBooks with a notch; on other displays it floats as a small island under the menu bar. on macOS 26 or later with Apple Intelligence turned on, simple requests run on Apple’s on-device model and don’t count toward any limit. on older Macs those use the cloud and count toward your daily and monthly limits. rewriting and drafting replies need the on-device model (or a model provider you connect yourself).' },
  { id: 'notarized', question: 'will macOS let me open heykiki?', text: 'yes. the download is signed and notarized by Apple, so it opens normally. drag heykiki to applications and double-click it. macOS may still ask once whether you want to open an app from the internet - that’s the usual first-launch prompt, not a Gatekeeper block.', answer: 'yes. the download is signed and notarized by Apple, so it opens normally. drag heykiki to applications and double-click it. macOS may still ask once whether you want to open an app from the internet - that’s the usual first-launch prompt, not a Gatekeeper block.' },
  { id: 'account', question: 'do i need an account?', text: 'no. the mac app never asks you to sign in. basic and pro are license keys you paste into the welcome tour. the island stays hidden until a key is active, and shows up as soon as you paste one - no restart. starting the pro trial at checkout does need a card. google on this website is optional and only for your heykiki.lol account.', answer: 'no. the mac app never asks you to sign in. basic and pro are license keys you paste into the welcome tour. the island stays hidden until a key is active, and shows up as soon as you paste one - no restart. starting the pro trial at checkout does need a card. google on this website is optional and only for your heykiki.lol account.' },
  { id: 'notch-free', question: 'is the notch free?', text: 'the download is free. the island (music, timers, battery, downloads, meetings…) shows after you paste a basic or pro license key. without a key, kiki stays out of the notch.', answer: 'the download is free. the island (music, timers, battery, downloads, meetings…) shows after you paste a basic or pro license key. without a key, kiki stays out of the notch.' },
  { id: 'data', question: 'what does kiki do with my data?', text: 'music, timers, calendar, clipboard and the rest of the island stay on your mac. speech-to-text is on your mac too. a question kiki can’t handle on your mac goes to our server, which asks OpenAI to answer it. it can search the web for something current, like the weather, so it’s also told roughly where you are, going by your internet address, never your mac’s location. if your question is about selected text, that text goes with it, only when you ask. a screenshot you ask for is saved on your desktop and is not sent. when kiki speaks in her natural voice (pro), the sentence she is about to say goes to our voice server. heykiki asks before each macOS permission and skips passwords and api keys on your clipboard. see the privacy page for details.', answer: 'music, timers, calendar, clipboard and the rest of the island stay on your mac. speech-to-text is on your mac too. a question kiki can’t handle on your mac goes to our server, which asks OpenAI to answer it. it can search the web for something current, like the weather, so it’s also told roughly where you are, going by your internet address, never your mac’s location. if your question is about selected text, that text goes with it, only when you ask. a screenshot you ask for is saved on your desktop and is not sent. when kiki speaks in her natural voice (pro), the sentence she is about to say goes to our voice server. heykiki asks before each macOS permission and skips passwords and api keys on your clipboard. see the privacy page for details.' },
  { id: 'say', question: 'what can i say to kiki?', text: 'with basic, type in the command panel: pause the music, set a timer, ask a question. with pro you can also talk: hold ⌃space and try “pause the music”, “volume 20%”, “open github on brave”, “make this more polite”, “remind me to call sam at 5” or “when my airpods connect, play music”. voice in and out is pro. on basic, a pro-only request shows a “see pro” card instead of an error. kiki can also ask you things, like “what would you like to hear?” when you say “play another song”, and she waits about 8 seconds for your answer. say “hey kiki” (or “hey kg”) to cut in while she’s talking or working. settings › ask kiki lists examples.', answer: 'with basic, type in the command panel: pause the music, set a timer, ask a question. with pro you can also talk: hold ⌃space and try “pause the music”, “volume 20%”, “open github on brave”, “make this more polite”, “remind me to call sam at 5” or “when my airpods connect, play music”. voice in and out is pro. on basic, a pro-only request shows a “see pro” card instead of an error. kiki can also ask you things, like “what would you like to hear?” when you say “play another song”, and she waits about 8 seconds for your answer. say “hey kiki” (or “hey kg”) to cut in while she’s talking or working. settings › ask kiki lists examples.' },
  { id: 'microphone', question: 'is the microphone always on?', text: 'no, and talking is a pro feature. by default kiki listens only while you hold ⌃space or after you tap the mic. hands-free “hey kiki” is off until you switch it on; then the microphone stays open (macOS shows its orange dot), a short beep means she heard “hey kiki” and is listening, sound is processed on your mac and nothing is recorded. it’s in beta, so you may sometimes need to say it again. the command panel’s commands tab also works from the keyboard: arrow keys to pick, return to run.', answer: 'no, and talking is a pro feature. by default kiki listens only while you hold ⌃space or after you tap the mic. hands-free “hey kiki” is off until you switch it on; then the microphone stays open (macOS shows its orange dot), a short beep means she heard “hey kiki” and is listening, sound is processed on your mac and nothing is recorded. it’s in beta, so you may sometimes need to say it again. the command panel’s commands tab also works from the keyboard: arrow keys to pick, return to run.' },
  { id: 'slow', question: 'will it slow my mac down?', text: 'no. it’s a native app that sleeps until something happens - a song changes, a file finishes, a meeting is close.', answer: 'no. it’s a native app that sleeps until something happens - a song changes, a file finishes, a meeting is close.' },
  {
    id: 'powers',
    question: 'what powers kiki?',
    text: POWERS_TEXT,
    answer: (
      <>
        kiki works thanks to{' '}
        <SponsorLink href="https://openai.com/" track="external:openai">OpenAI</SponsorLink>{' '}
        and{' '}
        <SponsorLink href="https://cartesia.ai/" track="external:cartesia" src="/sponsors/cartesia.svg" icon>
          Cartesia
        </SponsorLink>
        . answers from our server come from <SponsorLink href="https://openai.com/" track="external:openai">OpenAI</SponsorLink>, and kiki’s voice runs on{' '}
        <SponsorLink href="https://cartesia.ai/" track="external:cartesia">Cartesia</SponsorLink>
        . simple requests run on Apple’s on-device model on macOS 26 or later with Apple silicon and Apple Intelligence turned on. on older Macs everything uses the cloud and counts toward your limits.
      </>
    ),
  },
  { id: 'extensions', question: 'does it need browser extensions or my spotify login?', text: 'neither. it reads the spotify desktop app, or the open.spotify.com tab in brave — not chrome or safari. apple music is the music app on your mac. no logins, no extensions.', answer: 'neither. it reads the spotify desktop app, or the open.spotify.com tab in brave — not chrome or safari. apple music is the music app on your mac. no logins, no extensions.' },
  { id: 'plans', question: 'what’s the difference between basic and pro?', text: `basic is the island plus the command panel, typed chat, smart actions, spotify and apple music, timers, notes, reminders and browser tabs, and questions about selected text, with up to ${n(DEFAULT_LIMITS.basic.chat.day)} AI chats a day and ${n(DEFAULT_LIMITS.basic.chat.month)} a month. no voice. pro is everything in basic, plus voice in and out, voice choice, spoken alerts, ${n(DEFAULT_LIMITS.pro.chat.day)} AI chats a day and ${n(DEFAULT_LIMITS.pro.chat.month)} a month, and ${n(DEFAULT_LIMITS.pro.voice.day)} spoken characters a day and ${n(DEFAULT_LIMITS.pro.voice.month)} a month. it also opens apps and sites, types and sends (asks first), runs shortcuts, rewrites, rules, morning brief, clipboard memory, and deep work. the 7-day trial is smaller: ${n(DEFAULT_LIMITS.trial.chat.day)} AI chats a day (${n(DEFAULT_LIMITS.trial.chat.month)} in total) and ${n(DEFAULT_LIMITS.trial.voice.day)} spoken characters a day (${n(DEFAULT_LIMITS.trial.voice.month)} in total). requests kiki handles on your mac aren’t counted.`, answer: `basic is the island plus the command panel, typed chat, smart actions, spotify and apple music, timers, notes, reminders and browser tabs, and questions about selected text, with up to ${n(DEFAULT_LIMITS.basic.chat.day)} AI chats a day and ${n(DEFAULT_LIMITS.basic.chat.month)} a month. no voice. pro is everything in basic, plus voice in and out, voice choice, spoken alerts, ${n(DEFAULT_LIMITS.pro.chat.day)} AI chats a day and ${n(DEFAULT_LIMITS.pro.chat.month)} a month, and ${n(DEFAULT_LIMITS.pro.voice.day)} spoken characters a day and ${n(DEFAULT_LIMITS.pro.voice.month)} a month. it also opens apps and sites, types and sends (asks first), runs shortcuts, rewrites, rules, morning brief, clipboard memory, and deep work. the 7-day trial is smaller: ${n(DEFAULT_LIMITS.trial.chat.day)} AI chats a day (${n(DEFAULT_LIMITS.trial.chat.month)} in total) and ${n(DEFAULT_LIMITS.trial.voice.day)} spoken characters a day (${n(DEFAULT_LIMITS.trial.voice.month)} in total). requests kiki handles on your mac aren’t counted.` },
  { id: 'screen', question: 'can kiki see my screen all the time?', text: 'no. screen questions are paused for now. if you ask kiki to take a screenshot, she saves it on your desktop and does not send it. you can still ask about text: select it, then ask.', answer: 'no. screen questions are paused for now. if you ask kiki to take a screenshot, she saves it on your desktop and does not send it. you can still ask about text: select it, then ask.' },
  { id: 'license', question: 'how do the licenses work?', text: 'pick basic or pro on heykiki.lol, get a license key by email and paste it into the welcome tour (or settings › pro if you’re switching keys). it re-checks the key about once a day. a key works on up to 2 macs. pro includes a 7-day free trial (a card is needed, and you’re charged on day 8 unless you cancel). basic has no trial.', answer: 'pick basic or pro on heykiki.lol, get a license key by email and paste it into the welcome tour (or settings › pro if you’re switching keys). it re-checks the key about once a day. a key works on up to 2 macs. pro includes a 7-day free trial (a card is needed, and you’re charged on day 8 unless you cancel). basic has no trial.' },
  { id: 'trial-card', question: 'do i need a card for the pro trial?', text: `yes. a card is needed to start the 7-day pro trial, and the first charge is on day 8 unless you cancel. basic has no trial. cancel through the link in the dodo receipt email, or write to ${CONTACT_EMAIL}.`, answer: `yes. a card is needed to start the 7-day pro trial, and the first charge is on day 8 unless you cancel. basic has no trial. cancel through the link in the dodo receipt email, or write to ${CONTACT_EMAIL}.` },
  { id: 'cancel', question: 'how do i cancel or get a refund?', text: `email ${CONTACT_EMAIL} from the address you used to buy. we cancel basic or pro for you, and refund payments made in the last 7 days. details are on the refunds page.`, answer: `email ${CONTACT_EMAIL} from the address you used to buy. we cancel basic or pro for you, and refund payments made in the last 7 days. details are on the refunds page.` },
]

/** Extra questions for /faq only, so the homepage FAQ stays the same length. */
export const FAQ_PAGE_EXTRAS: FaqItem[] = [
  {
    id: 'dynamic-island',
    question: 'is heykiki a Dynamic Island for Mac?',
    text: 'yes. heykiki is a native macOS app that lives in the MacBook notch. hovering the notch opens a black island with music, a focus timer and short notices. on a Mac or display without a notch it floats as a small island under the menu bar.',
    answer: 'yes. heykiki is a native macOS app that lives in the MacBook notch. hovering the notch opens a black island with music, a focus timer and short notices. on a Mac or display without a notch it floats as a small island under the menu bar.',
  },
  {
    id: 'talk',
    question: 'can i talk to heykiki?',
    text: 'yes, on pro. hold ⌃space and talk; kiki speaks back only on pro. basic never speaks back. on basic you type in the ask tab of the command panel.',
    answer: 'yes, on pro. hold ⌃space and talk; kiki speaks back only on pro. basic never speaks back. on basic you type in the ask tab of the command panel.',
  },
  {
    id: 'intel',
    question: 'does heykiki work on Intel Macs?',
    text: 'no. heykiki needs an Apple silicon Mac (M1 or later) and macOS 14 Sonoma or later. Intel Macs are not supported.',
    answer: 'no. heykiki needs an Apple silicon Mac (M1 or later) and macOS 14 Sonoma or later. Intel Macs are not supported.',
  },
  {
    id: 'siri',
    question: 'does heykiki replace Siri?',
    text: 'no. heykiki does not replace Siri and does not connect to Siri. it is a separate macOS app in the notch. on pro you can talk to kiki; Siri stays the assistant built into macOS.',
    answer: 'no. heykiki does not replace Siri and does not connect to Siri. it is a separate macOS app in the notch. on pro you can talk to kiki; Siri stays the assistant built into macOS.',
  },
]

export const FAQ_PAGE_ITEMS: FaqItem[] = [...HOME_FAQS, ...FAQ_PAGE_EXTRAS]
