import type { Metadata } from 'next'
import Link from 'next/link'
import { SitePage } from '@/components/SitePage'
import { JsonLd } from '@/components/JsonLd'
import { breadcrumbList } from '@/lib/jsonld'
import { pageMetadata } from '@/lib/seo'
import { DOWNLOAD_REQUIREMENTS, DOWNLOAD_URL } from '@/lib/site'

export const metadata: Metadata = pageMetadata({
  title: 'Features',
  description:
    'What HeyKiki does in the MacBook notch: music, timers, notices, a file shelf, typed Kiki, and voice on Pro.',
  path: '/features',
})

export default function FeaturesPage() {
  return (
    <>
      <JsonLd data={breadcrumbList([{ name: 'HeyKiki', path: '/' }, { name: 'Features', path: '/features' }])} />
      <SitePage
        title="features."
        intro="heykiki is a native macOS app that lives in the MacBook notch. hovering opens a black island. clicking opens a command panel. typed kiki is on basic and pro. voice is pro only."
      >
        <section>
          <h2>the notch island</h2>
          <p>hover the notch and it opens into an island with your music, timers and the little things your mac wants to tell you. on a Mac or display without a notch it floats as a small island under the menu bar. the island shows after you paste a basic or pro license key. if kiki is already running and you connect a monitor, the notch asks whether she should show up on that monitor or stay on this mac. she moves only if you choose the monitor.</p>
        </section>
        <section>
          <h2>command panel</h2>
          <p>click the notch and a panel drops down. the tabs are commands, music, timer, saved and ask: search the web, open apps, save a note; the song playing, with its controls; 5, 15, 25 or 50 minutes, or your own; your notes and reminders, ready to copy; type a question, read the answer right there.</p>
        </section>
        <section>
          <h2>music</h2>
          <p>spotify from the desktop app or open.spotify.com in brave, or apple music from the music app. artwork, progress, play, pause and skip. no logins, no extensions.</p>
        </section>
        <section>
          <h2>timers and focus</h2>
          <p>25/5 or any length you like. the countdown takes the island while it runs, your music keeps playing, and a soft chime says you’re done.</p>
        </section>
        <section>
          <h2>notices</h2>
          <ul>
            <li>battery: charger in or out, and a heads-up at 20% and 10%.</li>
            <li>downloads: the moment a file finishes. click to show it in finder.</li>
            <li>calendar: your next meeting about 5 minutes early, with a join button for meet, zoom and teams.</li>
            <li>clipboard clips: a short notice after you copy something. copies from password managers and text that looks like a secret are skipped.</li>
            <li>bluetooth and audio output: a notice when airpods or another bluetooth device connects or disconnects, and when sound moves to airpods, headphones or speakers.</li>
            <li>volume in the notch: an optional volume hud. it is off until you switch it on.</li>
          </ul>
        </section>
        <section>
          <h2>file shelf</h2>
          <p>drop files on the notch to keep them on the files tab. open them, show them in finder, or drag them back out into any app.</p>
        </section>
        <section>
          <h2>typed kiki (basic and pro)</h2>
          <p>click the notch, open the ask tab and type. kiki can answer questions, work on selected text, search the web in your browser, point out controls on screen (needs accessibility), list browser tabs and open apps, add calendar events after you allow it, save notes and reminders, remember people and projects on your mac, and handle weather, currency, math, window snapping and volume. she can also open downloads, documents or the desktop, find a file, lock the mac, take a screenshot, switch dark mode, move herself to a monitor, and answer from earlier chats kept on this mac. a screenshot needs screen recording. locking the mac needs accessibility.</p>
        </section>
        <section>
          <h2>pro voice and spoken features</h2>
          <p>with pro, hold ⌃space and talk. in hands-free mode, saying “hey kiki” plays a short beep so you know she is listening. kiki speaks back only on pro. basic never speaks back. pro also adds voice choice, spoken alerts, mail drafts that are never sent by themselves, a morning brief and daily recap, spoken heads-ups before meetings, apple shortcuts (asks first), and rewriting or translating selected text. spoken replies start with the first finished sentence, so you hear her sooner. pro has higher AI limits than basic.</p>
        </section>
        <section>
          <h2>privacy and permissions</h2>
          <p>no account is needed in the mac app. speech-to-text runs on the mac. music, clipboard and calendar stay on the mac. a question kiki cannot handle locally goes to heykiki’s server, which uses OpenAI. kiki’s spoken voice (pro) uses Cartesia. heykiki asks before each macOS permission. see <Link href="/privacy">privacy</Link>.</p>
        </section>
        <section>
          <h2>requirements and download</h2>
          <p>{DOWNLOAD_REQUIREMENTS}. Intel Macs are not supported. download the signed and notarized app from heykiki.lol, not the Mac App Store. current version 1.0.0, launched 28 december 2026.</p>
          <p><a href={DOWNLOAD_URL}>download for mac</a> · <Link href="/pricing">pricing</Link> · <Link href="/faq">faq</Link> · <Link href="/">home</Link></p>
        </section>
        <section>
          <h2>basic and pro</h2>
          <div className="overflow-x-auto">
            <table className="mt-3 w-full border-collapse text-left text-[15px]">
              <caption className="sr-only">basic and pro comparison</caption>
              <thead>
                <tr className="border-b border-line text-ink">
                  <th className="py-2 pr-4 font-semibold"> </th>
                  <th className="py-2 pr-4 font-semibold">basic</th>
                  <th className="py-2 font-semibold">pro</th>
                </tr>
              </thead>
              <tbody>
                <tr className="border-b border-line"><td className="py-2 pr-4">island, command panel, typed chat</td><td className="py-2 pr-4">yes</td><td className="py-2">yes</td></tr>
                <tr className="border-b border-line"><td className="py-2 pr-4">voice in and out</td><td className="py-2 pr-4">no</td><td className="py-2">yes</td></tr>
                <tr className="border-b border-line"><td className="py-2 pr-4">trial</td><td className="py-2 pr-4">none</td><td className="py-2">7-day free trial</td></tr>
                <tr className="border-b border-line"><td className="py-2 pr-4">monthly</td><td className="py-2 pr-4">$9</td><td className="py-2">$14.99</td></tr>
                <tr><td className="py-2 pr-4">yearly</td><td className="py-2 pr-4">$86</td><td className="py-2">$144</td></tr>
              </tbody>
            </table>
          </div>
        </section>
      </SitePage>
    </>
  )
}
