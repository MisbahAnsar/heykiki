import type { Metadata } from 'next'
import Link from 'next/link'
import { SitePage } from '@/components/SitePage'
import { JsonLd } from '@/components/JsonLd'
import { breadcrumbList } from '@/lib/jsonld'
import { pageMetadata } from '@/lib/seo'

export const metadata: Metadata = pageMetadata({
  title: 'HeyKiki and other Mac notch apps',
  description:
    'A factual look at HeyKiki next to other Mac apps people compare it with: NotchNook, boring.notch, Alcove and Raycast.',
  path: '/compare',
})

/*
 * Competitor facts below were checked on 29 December 2026 from official pages only:
 * - NotchNook: https://getnotchnook.com/ and https://getnotchnook.com/faq
 * - boring.notch: https://github.com/TheBoredTeam/boring.notch (README)
 * - Alcove: https://tryalcove.com
 * - Raycast: https://www.raycast.com
 * Anything not stated on those pages is left out. This page does not rank or disparage other apps.
 */

export default function ComparePage() {
  return (
    <>
      <JsonLd data={breadcrumbList([{ name: 'HeyKiki', path: '/' }, { name: 'Compare', path: '/compare' }])} />
      <SitePage
        title="heykiki and other mac notch apps."
        intro="people looking for a mac notch app often also look at NotchNook, boring.notch and Alcove, and at launchers such as Raycast. this page lists only facts from those products’ own sites or repos, checked on 29 december 2026."
      >
        <section>
          <h2>heykiki</h2>
          <p>heykiki is a native macOS app for the MacBook notch. it needs Apple silicon and macOS 14 or later. Intel Macs are not supported. typed kiki is on basic and pro. voice is pro only. details: <Link href="/features">features</Link>, <Link href="/pricing">pricing</Link>.</p>
        </section>
        <section>
          <h2>NotchNook</h2>
          <p>from <a href="https://getnotchnook.com/">getnotchnook.com</a>: NotchNook is a Mac notch app for music, calendar, files and more. Pro needs Apple silicon and macOS 14.6 or later. Classic also runs on Intel Macs, with macOS 14.6 or later. both work on Macs without a notch. a license covers up to 2 Macs. there is a 48-hour free trial.</p>
        </section>
        <section>
          <h2>boring.notch</h2>
          <p>from the <a href="https://github.com/TheBoredTeam/boring.notch">boring.notch GitHub README</a>: it turns the MacBook notch into a music control center and also offers calendar integration, a file shelf with AirDrop, and a macOS HUD replacement. system requirements listed there are macOS 14 Sonoma or later, on Apple silicon or Intel.</p>
        </section>
        <section>
          <h2>Alcove</h2>
          <p>from <a href="https://tryalcove.com">tryalcove.com</a>: Alcove describes itself as a Dynamic Island for Mac, a native app, and requires macOS 15 or later.</p>
        </section>
        <section>
          <h2>Raycast</h2>
          <p>from <a href="https://www.raycast.com">raycast.com</a>: Raycast is a keyboard-first launcher with extensions and AI chat. it is not a notch app. the site offers a free download.</p>
        </section>
        <section>
          <h2>how to read this</h2>
          <p>these apps solve overlapping jobs in different ways. pick the one that matches the Mac you have and the features you actually need. heykiki’s own facts are on <Link href="/features">features</Link> and <Link href="/faq">faq</Link>.</p>
        </section>
      </SitePage>
    </>
  )
}
