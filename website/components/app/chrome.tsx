import type { ReactNode } from 'react'
import Link from 'next/link'
import { GhostMark, GhostTile } from '@/components/GhostMark'

/** Mesh + dotted grid used by analytics and account (21st.dev / Magic UI dashboard language). */
export function AppCanvas({ children }: { children: ReactNode }) {
  return (
    <div className="app-ui relative min-h-dvh overflow-x-hidden bg-[#f7f4ee]">
      <div className="pointer-events-none absolute inset-0 app-grid" aria-hidden="true" />
      <div className="pointer-events-none absolute -top-24 left-1/2 h-[460px] w-[820px] -translate-x-1/2 rounded-full bg-[radial-gradient(closest-side,rgb(255_157_80/0.38),transparent_72%)] blur-2xl" aria-hidden="true" />
      <div className="pointer-events-none absolute top-48 -left-16 h-[280px] w-[280px] rounded-full bg-[radial-gradient(closest-side,rgb(47_123_242/0.16),transparent_70%)] blur-2xl" aria-hidden="true" />
      <div className="pointer-events-none absolute top-[28rem] -right-10 h-[240px] w-[240px] rounded-full bg-[radial-gradient(closest-side,rgb(255_92_157/0.14),transparent_70%)] blur-2xl" aria-hidden="true" />
      <div className="relative">{children}</div>
    </div>
  )
}

export type ShellNavItem = {
  id: string
  label: string
  href?: string
  active?: boolean
  onClick?: () => void
}

/**
 * 21st.dev dashboard shell: dark sidebar + light workspace.
 * Matches the Analytics / Kestrel / Command Center layouts on 21st.dev/?qt=dashboard.
 */
export function AppShell({
  product,
  nav,
  tools,
  children,
  footer,
  className = '',
  plain = false,
}: {
  product: string
  nav: ShellNavItem[]
  tools?: ReactNode
  children: ReactNode
  footer?: ReactNode
  className?: string
  /** Flat canvas. Account uses this; analytics keeps the dotted grid and wash. */
  plain?: boolean
}) {
  return (
    <div className={`app-ui flex min-h-dvh ${plain ? 'bg-[#f6f6f4]' : 'bg-[#efece6]'} ${className}`}>
      <aside className="hidden w-[232px] shrink-0 flex-col bg-[#131316] text-white lg:sticky lg:top-0 lg:flex lg:h-dvh">
        <Link href="/" className="flex items-center gap-2.5 px-5 py-5 text-[15px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
          <span className="inline-grid size-8 place-items-center rounded-[28%] bg-white text-ink">
            <GhostMark className="w-[64%]" />
          </span>
          HeyKiki
        </Link>
        <p className="px-5 pb-2 text-[11px] font-semibold uppercase tracking-[0.16em] text-white/35">{product}</p>
        <nav aria-label={product} className="grid gap-0.5 px-3">
          {nav.map((item) => {
            const cls = `flex h-9 items-center rounded-lg px-3 text-[13.5px] font-medium transition ${item.active ? 'bg-white/10 text-white shadow-[inset_3px_0_0_#ff7d1f]' : 'text-white/55 hover:bg-white/5 hover:text-white'}`
            if (item.onClick) {
              return (
                <button key={item.id} type="button" aria-current={item.active ? 'page' : undefined} onClick={item.onClick} className={`${cls} cursor-pointer text-left`}>
                  {item.label}
                </button>
              )
            }
            return (
              <Link key={item.id} href={item.href ?? `#${item.id}`} aria-current={item.active ? 'page' : undefined} className={cls}>
                {item.label}
              </Link>
            )
          })}
        </nav>
        {footer && <div className="mt-auto border-t border-white/10 p-4 text-[12.5px] text-white/45">{footer}</div>}
      </aside>

      <div className="relative flex min-w-0 flex-1 flex-col">
        {!plain && (
          <>
            <div className="pointer-events-none absolute inset-0 app-grid opacity-70" aria-hidden="true" />
            <div className="pointer-events-none absolute -top-24 left-1/3 h-[380px] w-[640px] rounded-full bg-[radial-gradient(closest-side,rgb(255_157_80/0.28),transparent_72%)] blur-2xl" aria-hidden="true" />
          </>
        )}
        <header className={`relative z-20 flex flex-wrap items-center justify-between gap-3 border-b px-4 py-3 lg:px-7 ${plain ? 'border-[#e8e8e4] bg-[#f6f6f4]' : 'border-[#e4e0d8] bg-[#efece6]/85 backdrop-blur-md'} ${tools ? '' : 'lg:hidden'}`}>
          <div className="flex min-w-0 items-center gap-3 lg:hidden">
            <Link href="/" className="flex items-center gap-2 text-[15px] font-semibold" aria-label="HeyKiki home">
              <GhostTile className="size-8" />
              {product}
            </Link>
            <nav aria-label={product} className="flex gap-0.5 overflow-x-auto rounded-full bg-ink/5 p-0.5 text-[12.5px] font-medium">
              {nav.map((item) => {
                const cls = `h-8 shrink-0 rounded-full px-3 ${item.active ? 'bg-ink text-white' : 'text-ink-2'}`
                if (item.onClick) {
                  return <button key={item.id} type="button" onClick={item.onClick} className={cls}>{item.label}</button>
                }
                return <Link key={item.id} href={item.href ?? `#${item.id}`} className={cls}>{item.label}</Link>
              })}
            </nav>
          </div>
          {tools && <div className="ml-auto flex min-w-0 flex-wrap items-center justify-end gap-2">{tools}</div>}
        </header>
        <div className="relative z-10 flex-1 px-4 py-6 lg:px-8 lg:py-7">{children}</div>
      </div>
    </div>
  )
}

export function AppHeader({
  product,
  trailing,
  wide,
}: {
  product: string
  trailing?: ReactNode
  wide?: boolean
}) {
  return (
    <header className="sticky top-0 z-40 px-3 pt-3">
      <div
        className={`liquid-glass relative mx-auto flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-2 rounded-full px-3 py-1.5 sm:px-4 ${wide ? 'max-w-[1360px]' : 'max-w-[1120px]'}`}
        data-material="regular"
      >
        <span aria-hidden="true" className="lg-backdrop" />
        <span aria-hidden="true" className="lg-tint" />
        <span aria-hidden="true" className="lg-rim" />
        <Link href="/" className="relative flex min-w-0 items-center gap-2.5 text-[15px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
          <GhostTile className="size-8" />
          <span className="truncate">HeyKiki <span className="font-normal text-ink-3">{product}</span></span>
        </Link>
        {trailing && <div className="relative flex min-w-0 flex-wrap items-center justify-end gap-2">{trailing}</div>}
      </div>
    </header>
  )
}

/** Magic UI–style rotating shine border. Inner content sits on white. */
export function ShineFrame({ children, className = '' }: { children: ReactNode; className?: string }) {
  return (
    <div className={`relative overflow-hidden rounded-[28px] p-[1.5px] ${className}`}>
      <span className="app-shine-spin pointer-events-none absolute inset-[-55%] opacity-80" aria-hidden="true" />
      <div className="relative overflow-hidden rounded-[26.5px] bg-white">{children}</div>
    </div>
  )
}

export function DeltaChip({ dir, text }: { dir: 'up' | 'down' | 'flat'; text: string }) {
  const tone = dir === 'up' ? 'bg-leaf/15 text-[#0f7a43]' : dir === 'down' ? 'bg-coral/15 text-[#b02a2a]' : 'bg-wash text-ink-3'
  return (
    <span className={`inline-flex items-center gap-0.5 rounded-full px-1.5 py-0.5 font-mono text-[11px] font-medium tabular-nums ${tone}`}>
      {dir === 'up' ? '↑' : dir === 'down' ? '↓' : '→'} {text}
    </span>
  )
}

const iconBase = {
  viewBox: '0 0 24 24',
  fill: 'none',
  stroke: 'currentColor',
  strokeWidth: 1.9,
  strokeLinecap: 'round' as const,
  strokeLinejoin: 'round' as const,
  className: 'size-[18px]',
  'aria-hidden': true,
}

export const KpiIcon = {
  users: () => <svg {...iconBase}><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" /><circle cx="9" cy="7" r="4" /><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75" /></svg>,
  sessions: () => <svg {...iconBase}><rect x="3" y="4" width="18" height="16" rx="3" /><path d="M8 2v4M16 2v4M3 10h18" /></svg>,
  views: () => <svg {...iconBase}><path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z" /><circle cx="12" cy="12" r="3" /></svg>,
  pages: () => <svg {...iconBase}><path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01" /></svg>,
  time: () => <svg {...iconBase}><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></svg>,
  download: () => <svg {...iconBase}><path d="M12 3v12M7 10l5 5 5-5" /><path d="M4 19h16" /></svg>,
  pro: () => <svg {...iconBase}><path d="M12 3l2.2 6.4L21 10l-5.2 3.8L17.6 21 12 17.3 6.4 21l1.8-7.2L3 10l6.8-.6L12 3Z" /></svg>,
  signin: () => <svg {...iconBase}><path d="M15 3h4a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-4" /><path d="m10 17 5-5-5-5M15 12H3" /></svg>,
  errors: () => <svg {...iconBase}><circle cx="12" cy="12" r="9" /><path d="M12 8v5M12 16h.01" /></svg>,
  voice: () => <svg {...iconBase}><path d="M3 12h1.5M7 8v8M10.5 5v14M14 9v6M17.5 7v10M21 11v2" /></svg>,
}
