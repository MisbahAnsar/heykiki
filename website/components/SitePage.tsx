import type { ReactNode } from 'react'
import Link from 'next/link'
import { GhostTile } from './GhostMark'
import { Footer } from './Footer'

/** Shared chrome for public pages that are not the homepage. */
export function SitePage({
  title,
  intro,
  children,
}: {
  title: string
  intro: string
  children: ReactNode
}) {
  return (
    <>
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center justify-between">
          <Link href="/" className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
            <GhostTile className="size-8" />
            heykiki
          </Link>
          <nav aria-label="site" className="flex items-center gap-4 text-[14.5px] font-medium text-ink-2">
            <Link href="/features" className="transition hover:text-ink">features</Link>
            <Link href="/pricing" className="transition hover:text-ink">pricing</Link>
            <Link href="/faq" className="hidden transition hover:text-ink sm:inline">faq</Link>
            <Link href="/" className="transition hover:text-ink">home</Link>
          </nav>
        </div>
      </header>
      <main id="main" className="wrap max-w-[860px] py-14 sm:py-20">
        <h1 className="text-[clamp(36px,6vw,56px)] font-medium leading-[1.02] tracking-[-0.045em]">{title}</h1>
        <p className="mt-6 text-[17px] leading-[1.65] text-ink-2">{intro}</p>
        <div className="mt-10 grid gap-10 text-[16px] leading-[1.7] text-ink-2 [&_a]:font-medium [&_a]:text-ink [&_a]:underline [&_a]:decoration-line [&_a]:underline-offset-4 [&_h2]:text-[21px] [&_h2]:font-semibold [&_h2]:tracking-[-0.02em] [&_h2]:text-ink [&_h3]:text-[17px] [&_h3]:font-semibold [&_h3]:text-ink [&_li]:mt-1.5 [&_p+p]:mt-3 [&_ul]:mt-3 [&_ul]:list-disc [&_ul]:pl-5">
          {children}
        </div>
      </main>
      <Footer />
    </>
  )
}
