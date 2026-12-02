import type { Metadata } from 'next'
import { LegalPage } from '@/components/LegalPage'

export const metadata: Metadata = { title: 'Privacy', description: 'What HeyKiki collects, what stays on your Mac, and who else is involved.' }

export default function Privacy() {
  return (
    <LegalPage
      title="privacy."
      updated="2 december 2026"
      intro="the short version: the free app runs on your mac and doesn’t need an account. pro and the website’s optional sign-in add a few things that use our server, and this page says exactly what."
    >
      <section>
        <h2>the free app</h2>
        <ul>
          <li>everything (music, timers, battery, downloads, calendar, clipboard clips, bluetooth, volume) is read and shown on your mac. none of it is sent to us.</li>
          <li>there is no account, no analytics and no tracking in the app.</li>
          <li>one optional network call: album artwork is looked up from Apple’s public iTunes Search API using the song title and artist. you can turn it off in settings › music.</li>
          <li><b>talking to kiki.</b> your speech is turned into text on your mac and the audio isn’t recorded. kiki listens while you hold ⌃space or after you tap the mic. if you switch on hands-free “hey kiki” (off by default), the microphone stays open and sound is processed on your mac while someone is speaking; nothing is saved or sent to us.</li>
          <li><b>kiki’s voice.</b> the free app includes a monthly allowance of her natural voice. as described under pro below, the sentence she is about to say is sent to our server to make the audio.</li>
          <li><b>claude code</b> (only if you press connect). heykiki adds a hook to your claude code settings file after saving a backup, and keeps a copy for restoring it on your mac until you disconnect. claude code’s events reach heykiki over a local connection on your mac, and optional spoken updates use the macOS voice. none of this is sent to us.</li>
          <li>if you choose to connect your own ollama or openai-compatible provider for kiki’s actions, the text you ask about goes to that provider. it is off by default and heykiki shows you what will be sent and asks first.</li>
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
        <p>you never need an account for the free app. if you choose “continue with google” on this website, google tells us your email address, name and profile picture. we store them in our database (hosted by Supabase) together with when you joined, when you last visited and your plan (free or pro). we use this to show you your account and to count how many people use heykiki and how many are pro. we don’t read your google mail, contacts or anything else, and we don’t sell your data. email us to delete your account and everything we hold about it.</p>
      </section>
      <section>
        <h2>this website</h2>
        <p>heykiki.lol doesn’t use analytics or advertising cookies. if you sign in, a cookie keeps you signed in (it is strictly necessary and is removed when you sign out). our hosting provider keeps ordinary server logs (such as IP address and time of request) for security and reliability.</p>
      </section>
      <section>
        <h2>changes and your rights</h2>
        <p>if we add accounts or analytics later, we will update this page before they go live. you can ask us what we hold about you, or to delete it, at the email below. because most data stays on your mac, you can also remove it yourself by deleting the HeyKiki folder in Application Support.</p>
      </section>
    </LegalPage>
  )
}
