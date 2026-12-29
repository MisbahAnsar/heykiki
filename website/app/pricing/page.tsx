import type { Metadata } from 'next'
import Link from 'next/link'
import { GhostTile } from '@/components/GhostMark'
import { Footer } from '@/components/Footer'
import { Pricing } from '@/components/Pricing'
import { JsonLd } from '@/components/JsonLd'
import { breadcrumbList } from '@/lib/jsonld'
import { pageMetadata } from '@/lib/seo'
import { BASIC_PRICE, BASIC_YEARLY_PRICE, PRO_PRICE, PRO_YEARLY_PRICE } from '@/lib/site'

export const metadata: Metadata = pageMetadata({
  title: 'Pricing',
  description:
    'HeyKiki Basic is $9 a month or $86 a year, with no trial and no voice. Pro is $14.99 a month or $144 a year, with a 7-day free trial and Kiki’s voice.',
  path: '/pricing',
})

export default function PricingPage() {
  return (
    <>
      <JsonLd data={breadcrumbList([{ name: 'HeyKiki', path: '/' }, { name: 'Pricing', path: '/pricing' }])} />
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center justify-between">
          <Link href="/" className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
            <GhostTile className="size-8" />
            heykiki
          </Link>
          <nav aria-label="site" className="flex items-center gap-4 text-[14.5px] font-medium text-ink-2">
            <Link href="/features" className="transition hover:text-ink">features</Link>
            <Link href="/faq" className="transition hover:text-ink">faq</Link>
            <Link href="/" className="transition hover:text-ink">home</Link>
          </nav>
        </div>
      </header>
      <main id="main">
        <div className="wrap max-w-[860px] py-14 sm:py-16">
          <h1 className="text-[clamp(36px,6vw,56px)] font-medium leading-[1.02] tracking-[-0.045em]">pricing.</h1>
          <p className="mt-6 text-[17px] leading-[1.65] text-ink-2">
            two paid plans. a license key is emailed after checkout and pasted into heykiki. no account is needed in the mac app. basic has no voice and no trial. pro adds voice and starts with a 7-day free trial.
          </p>
          <div className="mt-8 overflow-x-auto">
            <table className="w-full border-collapse text-left text-[15px] text-ink-2">
              <caption className="sr-only">HeyKiki Basic and Pro prices</caption>
              <thead>
                <tr className="border-b border-line text-ink">
                  <th className="py-2 pr-4 font-semibold">plan</th>
                  <th className="py-2 pr-4 font-semibold">monthly</th>
                  <th className="py-2 font-semibold">yearly</th>
                </tr>
              </thead>
              <tbody>
                <tr className="border-b border-line">
                  <td className="py-2 pr-4">basic — no voice, no trial</td>
                  <td className="py-2 pr-4">${BASIC_PRICE}</td>
                  <td className="py-2">${BASIC_YEARLY_PRICE}</td>
                </tr>
                <tr>
                  <td className="py-2 pr-4">pro — voice, 7-day free trial</td>
                  <td className="py-2 pr-4">${PRO_PRICE}</td>
                  <td className="py-2">${PRO_YEARLY_PRICE}</td>
                </tr>
              </tbody>
            </table>
          </div>
          <p className="mt-4 text-[15px] leading-[1.65] text-ink-2">
            GST is included. checkout may show your local currency. refunds follow the{' '}
            <Link href="/refunds" className="font-medium text-ink underline decoration-line underline-offset-4">refunds</Link> page.
          </p>
        </div>
        <Pricing />
      </main>
      <Footer />
    </>
  )
}
