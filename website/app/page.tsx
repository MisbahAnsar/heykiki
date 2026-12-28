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

export default function Home() {
  return (
    <>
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
