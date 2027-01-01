import { AppIcon, type AppIconName } from './AppIcon'

/** Island notices and the file shelf that the clips above don't show. */
const island: { icon: AppIconName | 'airpods-drawn'; title: string; text: string }[] = [
  { icon: 'spotlight', title: 'clipboard clips', text: 'a short notice in the notch after you copy something. copies from password managers and text that looks like a secret are skipped.' },
  { icon: 'finder', title: 'file shelf', text: 'drop files on the notch to keep them on the files tab. open them, show them in finder, or drag them back out into any app.' },
  { icon: 'airpods-drawn', title: 'bluetooth & audio output', text: 'a notice when airpods or another bluetooth device connects or disconnects, with its battery when macOS reports it, and when sound moves to airpods, headphones or speakers.' },
  { icon: 'settings', title: 'volume in the notch', text: 'turn on the volume hud to see volume and mute in the notch. it’s off until you switch it on.' },
  { icon: 'macbook', title: 'a monitor just connected', text: 'if kiki is already running and you plug in a monitor, the notch asks where she should show up. she stays where she is until you pick the monitor or this mac.' },
]

/** What typed chat can do on Basic and Pro. Pro-only abilities stay in the pro section below. */
const typed: { icon: AppIconName | 'play-drawn'; title: string; text: string }[] = [
  { icon: 'heykiki', title: 'ask anything', text: 'type a question in the ask tab. select text, or copy it, and ask kiki to explain it.' },
  { icon: 'brave', title: 'browser search', text: '“search for swift concurrency”, “google the weather in mumbai” or “open a new tab and search for lofi beats”. kiki opens the search in your browser, on google or on youtube.' },
  { icon: 'accessibility', title: 'point it out', text: '“where’s the export button?” or “what does this button do?” kiki finds the control in the app in front, or in the app you name, and circles it on screen. needs accessibility.' },
  { icon: 'apps', title: 'browser tabs & open apps', text: '“what tabs do i have open?” or “which apps are open?” answered from your mac, never guessed.' },
  { icon: 'battery', title: 'your day on this mac', text: 'ask about your battery, your calendar, your next meeting, or the reminders and notes you saved, and kiki answers from your mac.' },
  { icon: 'apple-calendar', title: 'add calendar events', text: '“put lunch with sam on thursday at 1.” kiki shows the event and adds it to calendar only after you allow it.' },
  { icon: 'notes', title: 'notes & reminders', text: '“remind me to call ammi at 7” or “take a note…”. saved to reminders or notes, and listed in the saved tab.' },
  { icon: 'spotlight', title: 'remember people & projects', text: '“sam is my flatmate, he’s on…”. kiki remembers it and answers when you ask later. it stays on your mac.' },
  { icon: 'finder', title: 'folders & errors', text: 'pick a project folder and kiki summarizes it, read-only. or paste an error and ask her to diagnose it.' },
  { icon: 'calculator', title: 'weather, currency & nearby places', text: '“weather in mumbai tomorrow”, “100 usd to inr” or “coffee shops near me”, answered without using an AI chat.' },
  { icon: 'macbook', title: 'snap windows', text: '“snap left”, “right half”, “maximize” or “center” moves the window in front. needs accessibility.' },
  { icon: 'play-drawn', title: 'play on youtube', text: '“play lofi beats on youtube” opens the top video for you.' },
  { icon: 'finder', title: 'this mac, without waiting', text: '“open my downloads”, “find my resume”, “lock my mac”, “take a screenshot”, “turn on dark mode”, or “show kiki on the monitor”. these run on your mac. a screenshot needs screen recording, and locking needs accessibility.' },
  { icon: 'spotlight', title: 'earlier chats', text: '“what did i just ask?”, “what did you just say?” or “what did we talk about?”. kiki answers from chats kept on this mac. “clear the chat history” removes them.' },
  { icon: 'shortcuts', title: 'more than one at once', text: '“snap left and 100 usd to inr” runs both. this works when every part is a local shortcut, like snapping, weather, currency, nearby places, playing on youtube or the file shelf.' },
  { icon: 'privacy', title: 'when kiki asks first', text: 'adding a calendar event asks you first. snapping a window, changing the volume and saving a note or reminder happen right away.' },
]

/** Typed requests that need Pro. */
const typedPro: { icon: AppIconName | 'play-drawn'; title: string; text: string }[] = [
  { icon: 'mail', title: 'email drafts in mail', text: '“draft an email to sam saying i’ll be 10 minutes late” opens a draft in mail. it’s never sent by itself. if you ask kiki to send it, she asks you first.' },
  { icon: 'reminders', title: 'promise reminders', text: '“i promised priya the deck by friday.” kiki keeps it and reminds you about it.' },
]

function DrawnIcon({ kind }: { kind: 'airpods-drawn' | 'play-drawn' }) {
  return (
    <span aria-hidden="true" className="grid size-[38px] shrink-0 place-items-center rounded-[10px] bg-white text-ink shadow-[0_1px_2px_rgb(0_0_0/0.06)]">
      {kind === 'airpods-drawn' ? (
        <svg viewBox="0 0 24 24" className="size-[21px]" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d="M4 14v-2a8 8 0 0 1 16 0v2" />
          <rect x="3" y="13" width="4" height="7" rx="1.5" />
          <rect x="17" y="13" width="4" height="7" rx="1.5" />
        </svg>
      ) : (
        <svg viewBox="0 0 24 24" className="size-[21px]" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <circle cx="12" cy="12" r="9" />
          <path d="M10 8.5v7l5.5-3.5z" fill="currentColor" />
        </svg>
      )}
    </span>
  )
}

function Item({ icon, title, text }: { icon: AppIconName | 'airpods-drawn' | 'play-drawn'; title: string; text: string }) {
  return (
    <li className="flex gap-3.5 rounded-[22px] bg-wash p-5">
      {icon === 'airpods-drawn' || icon === 'play-drawn' ? <DrawnIcon kind={icon} /> : <AppIcon name={icon} size={38} />}
      <div>
        <h3 className="text-[16px] font-semibold tracking-[-0.01em]">{title}</h3>
        <p className="mt-1 text-[14.5px] leading-[1.55] text-ink-2">{text}</p>
      </div>
    </li>
  )
}

export function MoreFeatures() {
  return (
    <section id="more" data-track-section="more" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="more-title">
      <div className="grid gap-6 md:grid-cols-2 md:items-end">
        <h2 id="more-title" className="text-[clamp(34px,4.4vw,52px)] font-medium leading-[1.04] tracking-[-0.045em]">
          more in the notch.
        </h2>
        <p className="max-w-[440px] text-[17px] leading-[1.6] text-ink-2 md:justify-self-end">
          small notices and a shelf for your files, on basic and pro.
        </p>
      </div>
      <ul className="mt-10 grid gap-4 sm:grid-cols-2">
        {island.map((it) => <Item key={it.title} {...it} />)}
      </ul>

      <div className="mt-20 grid gap-6 md:mt-28 md:grid-cols-2 md:items-end">
        <div>
          <span className="inline-block rounded-full bg-ink px-2.5 py-1 font-mono text-[11px] font-semibold uppercase tracking-wider text-white">basic &amp; pro</span>
          <h2 id="typed-title" className="mt-4 text-[clamp(34px,4.4vw,52px)] font-medium leading-[1.04] tracking-[-0.045em]">
            type to kiki.
          </h2>
        </div>
        <p className="max-w-[440px] text-[17px] leading-[1.6] text-ink-2 md:justify-self-end">
          click the notch, open the ask tab and type. on basic and pro, kiki answers and does things on your mac.
        </p>
      </div>
      <ul aria-labelledby="typed-title" className="mt-10 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {typed.map((it) => <Item key={it.title} {...it} />)}
      </ul>

      <div className="mt-14 flex flex-wrap items-center gap-3">
        <span className="inline-block rounded-full bg-ink px-2.5 py-1 font-mono text-[11px] font-semibold uppercase tracking-wider text-white">pro</span>
        <h3 id="typed-pro-title" className="text-[20px] font-semibold tracking-[-0.02em]">more typed requests, with pro.</h3>
      </div>
      <ul aria-labelledby="typed-pro-title" className="mt-5 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {typedPro.map((it) => <Item key={it.title} {...it} />)}
      </ul>
    </section>
  )
}
