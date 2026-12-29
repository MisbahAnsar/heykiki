import type { Metadata } from 'next'
import { Nav } from '@/components/Nav'
import { ScrollOnArrive } from '@/components/SmartLink'
import { Hero } from '@/components/Hero'
import { Features, Statement, WorksWith } from '@/components/Features'
import { MoreFeatures } from '@/components/MoreFeatures'
import { Kiki } from '@/components/Kiki'
import { AsksFirst, How } from '@/components/AsksFirst'
import { Pricing } from '@/components/Pricing'
import { Faq } from '@/components/Faq'
import { EndCta, Footer } from '@/components/Footer'
import { JsonLd } from '@/components/JsonLd'
import { homeGraph } from '@/lib/jsonld'
import { pageMetadata } from '@/lib/seo'

export const metadata: Metadata = pageMetadata({
  title: 'HeyKiki - AI assistant and Dynamic Island for your Mac notch',
  description:
    'HeyKiki is a macOS app for the MacBook notch on Apple silicon, with music, timers, meetings, a file shelf, typed AI chat, and voice with Kiki on Pro.',
  path: '/',
  absoluteTitle: true,
})

export default function Home() {
  return (
    <>
      <JsonLd data={homeGraph()} />
      <ScrollOnArrive />
      <Nav />
      <main id="main">
        <Hero />
        <WorksWith />
        <Statement />
        <Features />
        <MoreFeatures />
        <Kiki />
        <AsksFirst />
        <How />
        <Pricing />
        <Faq />
        <EndCta />
      </main>
      <Footer />
    </>
  )
}
