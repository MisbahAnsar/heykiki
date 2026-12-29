import type { Metadata } from 'next'
import Link from 'next/link'
import { SitePage } from '@/components/SitePage'
import { JsonLd } from '@/components/JsonLd'
import { breadcrumbList } from '@/lib/jsonld'
import { pageMetadata } from '@/lib/seo'
import { DOWNLOAD_REQUIREMENTS } from '@/lib/site'

export const metadata: Metadata = pageMetadata({
  title: 'Changelog',
  description: 'HeyKiki 1.0.0 launched on 28 December 2026. The first public release of the Mac notch app.',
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
          <h2>1.0.0 — 28 december 2026</h2>
          <p>first public release. a native macOS app for the MacBook notch, downloaded from heykiki.lol. {DOWNLOAD_REQUIREMENTS}. Intel Macs are not supported.</p>
          <p>the sparkle appcast for this version is at <a href="/appcast.xml">/appcast.xml</a>. later versions will be added here when they ship.</p>
          <p><Link href="/features">features</Link> · <Link href="/">home</Link></p>
        </section>
      </SitePage>
    </>
  )
}
