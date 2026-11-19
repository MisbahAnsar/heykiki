import Link from 'next/link'
import { GhostTile } from './GhostMark'
import { Footer } from './Footer'
import { CONTACT_EMAIL } from '@/lib/site'

export function LegalPage({ title, updated, intro, children, hideUpdated = false }: { title: string; updated: string; intro: string; children: React.ReactNode; hideUpdated?: boolean }) {
  return (
    <>
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center justify-between">
          <Link href="/" className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
            <GhostTile className="size-8" />
            heykiki
          </Link>
          <Link href="/" className="text-[14.5px] font-medium text-ink-2 transition hover:text-ink">← back to home</Link>
        </div>
      </header>
      <main id="main" className="wrap max-w-[760px] py-14 sm:py-20">
        <h1 className="text-[clamp(36px,6vw,56px)] font-medium leading-[1.02] tracking-[-0.045em]">{title}</h1>
        {!hideUpdated && <p className="mt-3 text-[13.5px] text-ink-3">last updated {updated}</p>}
        <p className="mt-6 text-[17px] leading-[1.65] text-ink-2">{intro}</p>
        <div className="mt-10 grid gap-9 text-[16px] leading-[1.7] text-ink-2 [&_a]:font-medium [&_a]:text-ink [&_a]:underline [&_a]:decoration-line [&_a]:underline-offset-4 [&_h2]:text-[21px] [&_h2]:font-semibold [&_h2]:tracking-[-0.02em] [&_h2]:text-ink [&_li]:mt-1.5 [&_p+p]:mt-3 [&_ul+p]:mt-3 [&_ul]:mt-3 [&_ul]:list-disc [&_ul]:pl-5">
          {children}
        </div>
        <p className="mt-12 border-t border-line pt-6 text-[14.5px] text-ink-3">
          questions? write to <a className="font-medium text-ink underline decoration-line underline-offset-4" href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>.
        </p>
      </main>
      <Footer />
    </>
  )
}
