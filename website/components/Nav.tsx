'use client'

import { useState } from 'react'
import { motion, useMotionValueEvent, useReducedMotion, useScroll } from 'motion/react'
import { GhostTile } from './GhostMark'
import { AppleLogo } from './Icons'
import { SignInButton } from './SignIn'
import { SmartLink } from './SmartLink'
import { DOWNLOAD_URL } from '@/lib/site'

const links = [
  { href: '#features', label: 'features' },
  { href: '#kiki', label: 'kiki' },
  { href: '#pricing', label: 'pricing' },
  { href: '#faq', label: 'faq' },
] as const

function ScrollEdge({ active }: { active: boolean }) {
  return (
    <div
      aria-hidden="true"
      className="scroll-edge pointer-events-none absolute inset-x-0 top-0 h-24"
      data-active={active ? 'true' : 'false'}
    >
      <div className="scroll-edge-layer" />
      <div className="scroll-edge-tint" />
    </div>
  )
}

function GlassPill({
  children,
  material,
}: {
  children: React.ReactNode
  material: 'clear' | 'regular'
}) {
  return (
    <div className="liquid-glass relative flex h-14 items-center gap-2 px-3 sm:px-5" data-material={material} style={{ borderRadius: 9999 }}>
      <span aria-hidden="true" className="lg-backdrop" />
      <span aria-hidden="true" className="lg-tint" />
      <span aria-hidden="true" className="lg-rim" />
      {children}
    </div>
  )
}

export function Nav() {
  const { scrollY } = useScroll()
  const reduce = useReducedMotion()
  const [compact, setCompact] = useState(false)

  useMotionValueEvent(scrollY, 'change', (y) => {
    setCompact((was) => (was ? y > 12 : y > 40))
  })

  return (
    <header className="pointer-events-none fixed inset-x-0 top-0 z-50">
      <ScrollEdge active={compact} />
      <div className="relative px-3 pt-3 sm:px-4">
        <motion.div
          animate={{ maxWidth: compact ? 840 : 1120, y: compact ? -2 : 0 }}
          className="pointer-events-auto mx-auto"
          initial={false}
          style={{ maxWidth: 1120 }}
          transition={reduce ? { duration: 0 } : { type: 'spring', stiffness: 300, damping: 34, mass: 0.9 }}
        >
          <GlassPill material={compact ? 'regular' : 'clear'}>
            <SmartLink href="/" className="relative flex shrink-0 items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
              <GhostTile className="size-8" />
              heykiki
            </SmartLink>
            <nav aria-label="Primary" className="relative ml-auto flex min-w-0 items-center gap-0.5 sm:gap-1">
              {links.map((l) => (
                <SmartLink
                  key={l.href}
                  href={l.href}
                  data-track={`nav:${l.label}`}
                  className="hidden rounded-full px-2.5 py-1.5 text-[14.5px] font-medium text-ink-2 transition hover:bg-black/5 hover:text-ink sm:inline md:px-3"
                >
                  {l.label}
                </SmartLink>
              ))}
              <SignInButton className="hidden rounded-full px-2.5 py-1.5 text-[14.5px] font-medium text-ink-2 transition hover:bg-black/5 hover:text-ink sm:inline md:px-3" />
              <SmartLink
                href={DOWNLOAD_URL}
                data-track="download:nav"
                className="ml-1 inline-flex h-9 items-center gap-1.5 rounded-full bg-ink px-3.5 text-[13.5px] font-medium text-white transition hover:bg-black"
              >
                <AppleLogo className="size-3.5" />
                download
              </SmartLink>
            </nav>
          </GlassPill>
        </motion.div>
      </div>
    </header>
  )
}
