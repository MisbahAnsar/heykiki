import { Nav } from '@/components/Nav'
import { Hero } from '@/components/Hero'
import { Features, Statement, WorksWith } from '@/components/Features'
import { Kiki } from '@/components/Kiki'
import { AsksFirst, How } from '@/components/AsksFirst'
import { Pricing } from '@/components/Pricing'
import { Faq } from '@/components/Faq'
import { EndCta, Footer } from '@/components/Footer'

export default function Home() {
  return (
    <>
      <a href="#main" className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-[60] focus:rounded-full focus:bg-ink focus:px-4 focus:py-2 focus:text-white">
        skip to content
      </a>
      <Nav />
      <main id="main">
        <Hero />
        <WorksWith />
        <Statement />
        <Features />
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
