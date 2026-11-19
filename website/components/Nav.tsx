import Link from 'next/link'
import { GhostTile } from './GhostMark'
import { AppleLogo } from './Icons'
import { SmartLink } from './SmartLink'
import { DOWNLOAD_URL } from '@/lib/site'

export function Nav() {
  return (
    <header className="sticky top-0 z-50 border-b border-transparent bg-white/75 backdrop-blur-xl supports-[backdrop-filter]:bg-white/60">
      <div className="wrap flex h-16 items-center justify-between">
        <Link href="/" className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
          <GhostTile className="size-8" />
          heykiki
        </Link>
        <nav aria-label="Main" className="flex items-center gap-1 text-[14.5px] font-medium text-ink-2">
          <SmartLink href="#features" className="hidden rounded-full px-3 py-2 transition hover:text-ink sm:block">features</SmartLink>
          <SmartLink href="#kiki" className="hidden rounded-full px-3 py-2 transition hover:text-ink sm:block">kiki</SmartLink>
          <SmartLink href="#pricing" className="hidden rounded-full px-3 py-2 transition hover:text-ink sm:block">pricing</SmartLink>
          <SmartLink href="#faq" className="hidden rounded-full px-3 py-2 transition hover:text-ink md:block">faq</SmartLink>
          <a href="/account" className="hidden rounded-full px-3 py-2 transition hover:text-ink md:block">sign in</a>
          <SmartLink
            href={DOWNLOAD_URL}
            className="ml-2 inline-flex h-9 items-center gap-1.5 rounded-full bg-ink px-4 text-[14px] font-medium text-white transition hover:bg-black"
          >
            <AppleLogo className="size-3.5" />
            download
          </SmartLink>
        </nav>
      </div>
    </header>
  )
}
