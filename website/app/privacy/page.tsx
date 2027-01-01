import type { Metadata } from 'next'
import { LegalPage } from '@/components/LegalPage'
import { pageMetadata } from '@/lib/seo'

export const metadata: Metadata = pageMetadata({
  title: 'Privacy',
  description: 'What HeyKiki collects, what stays on your Mac, and who else is involved.',
  path: '/privacy',
})

export default function Privacy() {
  return (
    <LegalPage
      title="privacy."
      updated="1 january 2027"
      intro="the short version: the mac app doesn’t need an account. the island needs a basic or pro key. pro and the website’s optional sign-in add a few things that use our server, and this page says exactly what."
    >
      <section>
        <h2>on your mac</h2>
        <ul>
          <li>everything on the island (music, timers, battery, downloads, calendar, clipboard clips, bluetooth, volume) is read and shown on your mac. none of it is sent to us. the island shows after you paste a basic or pro license key.</li>
          <li>there is no account, no analytics and no tracking in the app.</li>
          <li>one optional network call: album artwork is looked up from Apple’s public iTunes Search API using the song title and artist. you can turn it off in settings › music.</li>
          <li><b>talking to kiki (pro).</b> your speech is turned into text on your mac and the audio isn’t recorded. kiki listens while you hold ⌃space or after you tap the mic. if you switch on hands-free “hey kiki” (off by default), the microphone stays open and sound is processed on your mac while someone is speaking; the audio is never saved or sent to us; the words of a request may be sent as described below.</li>
          <li>if you choose to connect your own ollama or openai-compatible provider for kiki’s actions, the text you ask about goes to that provider. it is off by default and heykiki shows you what will be sent and asks first.</li>
        </ul>
      </section>
      <section>
        <h2>asking kiki (basic and pro)</h2>
        <ul>
          <li><b>your questions.</b> a question kiki can’t handle on your mac is sent to our server, which sends it, with recent turns of the conversation, to <a href="https://openai.com">OpenAI</a>’s API to be answered. OpenAI does not train on API data by default, and may keep it for up to 30 days to watch for abuse. things that look like passwords or api keys are removed first.</li>
          <li><b>looking things up.</b> when an answer needs something current (the weather, news, a score, a price), OpenAI searches the web for it, so words from your question can reach the search services and websites it uses. so that an answer fits where you are, we send that along with your questions, roughly: the country and time zone our hosting provider works out from your internet address, and the city only when the answer may depend on it, like the weather. the app never asks for your mac’s location, and we don’t store any of this. the pages an answer came from are shown as links under it, and kept with it in your chat history on your mac. selected text and what’s on your screen are never looked up.</li>
          <li><b>your screen.</b> screen questions are paused: kiki does not look at your screen to answer a question, and a picture is not sent. if you ask her to take a screenshot, she saves that picture on your desktop and does not send it. an older copy of the app may still attach a picture to a question; our server drops it before the question goes anywhere, and doesn’t store it.</li>
          <li><b>what you’re pointing at.</b> when your question refers to it (“explain this”, “fix this”, “this page”), the app also sends the name of the app in front, its window title, the selected text (up to 4,000 characters) and, in safari, brave, chrome, edge or arc where you have allowed automation, the tab’s title and address without anything after a “?”. things that look like passwords or api keys are removed first.</li>
          <li><b>usage limits.</b> to enforce daily and monthly limits we count requests, web look-ups and spoken characters against a one-way hash of your license key (for voice previews without a key, of your ip address), never the key itself and never what you asked. old counts are deleted after their day or month has passed.</li>
        </ul>
      </section>
      <section>
        <h2>heykiki pro</h2>
        <ul>
          <li><b>kiki’s voice.</b> when kiki speaks with the natural voice, the sentence she is about to say is sent to our server, which asks <a href="https://cartesia.ai">Cartesia</a> to turn it into audio and returns the audio to your mac. we don’t store the text or the audio. Cartesia handles the request under its own privacy policy.</li>
          <li><b>your license key.</b> when you activate a key, the app sends the key and your mac’s name to our server, which checks it with Dodo Payments. the app re-checks about once a day so cancelled or refunded subscriptions stop working.</li>
          <li><b>what kiki remembers</b> stays on your mac in <code>~/Library/Application Support/HeyKiki</code>: things you copied recently (up to 40 items for 3 days; passwords and api keys are skipped), your focus sessions and streak, promises you asked her to remember, and your first name from your mac account. “erase kiki’s memory” in settings › pro clears it.</li>
          <li><b>reminders, notes and replies.</b> kiki adds a reminder or note only when you ask her to (with an optional confirmation in settings), shows reminders in the notch when they are due, and drafts replies only to copy them after you approve.</li>
          <li><b>acting in other apps and rules.</b> when you ask, kiki can open apps and websites, look at the addresses of your browser tabs to reuse one that is already open, type into the app you’re using, press return to send, and run your macOS shortcuts. she asks before sending, replacing text or running a shortcut unless you’ve chosen “always allow”. your rules are saved on your mac.</li>
        </ul>
      </section>
      <section>
        <h2>payments</h2>
        <p>payments are handled by <a href="https://dodopayments.com">Dodo Payments</a>, our merchant of record. we never see your card number. dodo shares the purchase details we need to give you a license key (such as your email) and sends the key to you by email.</p>
      </section>
      <section>
        <h2>macOS permissions</h2>
        <p>heykiki asks before each permission and uses it only for the feature you turned on: calendar (meeting heads-up and briefs), reminders and notes (quick capture), microphone and speech recognition (talking to kiki, done on your mac), bluetooth (device notices), accessibility (reading text you selected, typing for you and replacing text you approve; if an app such as a browser doesn’t expose your selection, kiki briefly presses ⌘C only when you ask her to work on it, then puts your clipboard back), and automation for spotify, apple music, your browser and notes (playing music, opening a site, or adding a note when you ask).</p>
      </section>
      <section>
        <h2>your account (only if you sign in)</h2>
        <p>you never need a website account for the mac app. if you choose “continue with google” on this website, google tells us your email address, name and profile picture. we store them in our database (hosted by Supabase) together with when you joined, when you last visited and your plan. we use this to show you your account and to count how many people use heykiki. while you’re signed in, the website analytics described below also link what you do on the site to your account. we don’t read your google mail, contacts or anything else, and we don’t sell your data. email us to delete your account and everything we hold about it.</p>
      </section>
      <section>
        <h2>this website</h2>
        <p>heykiki.lol measures how the site is used with a small analytics system that we run ourselves, in our own database (hosted by Supabase). there are no third-party analytics or advertising scripts, no advertising cookies and no fingerprinting. this is about the website only: the mac app has no analytics.</p>
        <ul>
          <li><b>what we record.</b> for each page you open: the page address without anything after a “?”, the site you came from (only its domain, like google.com), any utm campaign tags in the link, and a rough device type (desktop, phone or tablet), browser, operating system and country. we also record clicks on our own buttons and links (download, get pro, menu links, faq questions, outside links we show, sign in and sign out), how far down a page you scroll (25, 50, 75 and 100%), roughly how long a page was open on screen, and javascript errors your browser hits (with email addresses and query strings removed).</li>
          <li><b>what we never record.</b> anything you type, form contents, the text of pages, your ip address, or your user-agent string. the country comes from a header our hosting provider adds, and your ip address is not saved by us.</li>
          <li><b>how a visit is grouped.</b> a random code in your browser’s session storage (not a cookie) ties one visit together. it disappears when you close the tab and is replaced after 30 minutes of inactivity. to count unique visitors in a day, our server turns your ip address and browser details plus a random daily salt into a one-way code and keeps only that code. the salt is deleted after two days, so the codes can’t be recomputed or linked from one day to the next.</li>
          <li><b>if you sign in.</b> events from that visit (and later visits while you’re signed in) are also tied to your account, so we can see how people use the site, for example that someone signed in, clicked download and looked at pricing. email us to delete your account and this activity goes with it.</li>
          <li><b>opting out.</b> if your browser sends do not track or global privacy control, the analytics code doesn’t run and the server records nothing. visits from bots are ignored too.</li>
          <li><b>how long, and who sees it.</b> raw events are deleted after 180 days. only the site owner can see them, on a private page that needs a signed-in, approved account. we don’t sell this data or share it with anyone.</li>
          <li><b>cookies.</b> because the analytics use no cookies, there is nothing to consent to and so no cookie banner. if you sign in, one cookie keeps you signed in; it is strictly necessary and is removed when you sign out.</li>
          <li><b>server logs.</b> our hosting provider keeps ordinary server logs (such as ip address and time of request) for security and reliability. that is separate from the analytics above.</li>
        </ul>
      </section>
      <section>
        <h2>changes and your rights</h2>
        <p>if we change what we collect, we will update this page before it goes live. you can ask us what we hold about you, or to delete it, at the email below. because most data stays on your mac, you can also remove it yourself by deleting the HeyKiki folder in Application Support.</p>
      </section>
    </LegalPage>
  )
}
