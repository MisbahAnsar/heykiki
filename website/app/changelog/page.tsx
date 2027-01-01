import type { Metadata } from 'next'
import Link from 'next/link'
import { SitePage } from '@/components/SitePage'
import { JsonLd } from '@/components/JsonLd'
import { breadcrumbList } from '@/lib/jsonld'
import { pageMetadata } from '@/lib/seo'
import { DOWNLOAD_REQUIREMENTS } from '@/lib/site'

export const metadata: Metadata = pageMetadata({
  title: 'Changelog',
  description: 'HeyKiki 1.0.0 launched on 28 December 2026. Later 1.0.0 builds are listed here when they ship.',
  path: '/changelog',
})

export default function ChangelogPage() {
  return (
    <>
      <JsonLd data={breadcrumbList([{ name: 'HeyKiki', path: '/' }, { name: 'Changelog', path: '/changelog' }])} />
      <SitePage
        title="changelog."
        intro="only released versions are listed here. heykiki 1.0.0 is the first public release."
      >
        <section>
          <h2>1.0.0 (27) — 1 january 2027</h2>
          <p>hands-free “hey kiki” plays a short beep when kiki starts listening. spoken replies begin with the first finished sentence. connecting a monitor while kiki is running asks on the notch before she moves. typed and spoken requests can open downloads, documents or the desktop, find a file, lock the mac, take a screenshot, switch dark mode, and answer from earlier chats on this mac.</p>
          <p>the sparkle appcast for this version is at <a href="/appcast.xml">/appcast.xml</a>.</p>
        </section>
        <section>
          <h2>1.0.0 — 28 december 2026</h2>
          <p>first public release. a native macOS app for the MacBook notch, downloaded from heykiki.lol. {DOWNLOAD_REQUIREMENTS}. Intel Macs are not supported.</p>
          <p><Link href="/features">features</Link> · <Link href="/">home</Link></p>
        </section>
      </SitePage>
    </>
  )
}
