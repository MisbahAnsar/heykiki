import Image from 'next/image'
import { GhostMark, GhostTile } from './GhostMark'
import { AppleLogo } from './Icons'
import { SmartLink } from './SmartLink'
import { DownloadNote } from './DownloadNote'
import { CONTACT_EMAIL, DOWNLOAD_REQUIREMENTS, DOWNLOAD_URL } from '@/lib/site'

export function EndCta() {
  return (
    <section className="px-3 pb-6 sm:px-6" aria-labelledby="end-title">
      <div className="relative isolate mx-auto max-w-[1320px] overflow-hidden rounded-[28px] px-6 py-20 text-center sm:rounded-[36px] sm:py-28">
        <Image src="/sky/scene.jpg" alt="" fill sizes="100vw" className="-z-10 object-cover" />
        <div className="absolute inset-0 -z-10 bg-[radial-gradient(50%_60%_at_50%_30%,rgb(255_236_200/0.75),transparent_75%)]" />
        <GhostMark className="mx-auto w-16 animate-float text-white drop-shadow-[0_14px_20px_rgb(20_50_90/0.3)]" eyes="#131316" />
        <h2 id="end-title" className="mt-6 text-[clamp(48px,9vw,112px)] font-medium leading-[0.95] tracking-[-0.055em]">meet kiki.</h2>
        <p className="mx-auto mt-4 max-w-[460px] text-[18px] text-ink-2">your notch has been waiting for a friend. free on your mac, in about a minute.</p>
        <SmartLink href={DOWNLOAD_URL} data-track="download:end-cta" className="mt-8 inline-flex h-12 items-center gap-2 rounded-full bg-ink px-6 text-[15.5px] font-medium text-white shadow-[0_12px_28px_-10px_rgb(0_0_0/0.6)] transition hover:bg-black">
          <AppleLogo className="size-4" /> download for mac
        </SmartLink>
        <DownloadNote className="mx-auto mt-3" />
      </div>
    </section>
  )
}

export function Footer() {
  // [label, href, stable analytics name]
  const cols: [string, [string, string, string][]][] = [
    ['product', [['download', DOWNLOAD_URL, 'download:footer'], ['pricing', '/#pricing', 'nav:footer-pricing'], ['kiki', '/#kiki', 'nav:footer-kiki'], ['faq', '/#faq', 'nav:footer-faq']]],
    ['heykiki', [['contact', `mailto:${CONTACT_EMAIL}`, 'contact:footer'], ['x / twitter', 'https://x.com/Misbahtwts', 'external:x'], ['credits', '#credits', 'nav:footer-credits']]],
    ['legal', [['privacy', '/privacy', 'legal:privacy'], ['terms', '/terms', 'legal:terms'], ['refunds', '/refunds', 'legal:refunds']]],
  ]
  return (
    <footer className="wrap pb-12 pt-14">
      <div className="grid gap-10 md:grid-cols-[1.4fr_repeat(3,1fr)]">
        <div>
          <div className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]"><GhostTile className="size-8" />heykiki</div>
          <p className="mt-3 max-w-[260px] text-[14px] leading-[1.6] text-ink-2">a tiny ghost in your notch that runs your mac’s day.</p>
        </div>
        {cols.map(([title, links]) => (
          <nav key={title} aria-label={title}>
            <h2 className="text-[13px] font-medium text-ink-3">{title}</h2>
            <ul className="mt-3 grid gap-2 text-[14.5px]">
              {links.map(([l, href, track]) => (
                <li key={l}><SmartLink className="text-ink-2 transition hover:text-ink" href={href} data-track={track} title={href === DOWNLOAD_URL ? DOWNLOAD_REQUIREMENTS : undefined}>{l}</SmartLink></li>
              ))}
            </ul>
          </nav>
        ))}
      </div>
      <div id="credits" className="mt-12 flex flex-col gap-2 border-t border-line pt-6 text-[12.5px] text-ink-3 sm:flex-row sm:justify-between">
        <span>© {new Date().getFullYear()} heykiki. made with sunshine.</span>
        <span>sky photo: Aaron Guzman (CC0) · type: Inter, Instrument Serif, Geist Mono</span>
      </div>
    </footer>
  )
}
