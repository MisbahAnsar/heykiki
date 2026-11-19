'use client'

import { useEffect } from 'react'
import { usePathname, useRouter } from 'next/navigation'

const KEY = 'hk-scroll-to'

function scrollToId(id: string, smooth = true) {
  const el = document.getElementById(id)
  if (!el) return
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  el.scrollIntoView({ behavior: smooth && !reduce ? 'smooth' : 'auto', block: 'start' })
}

/**
 * A link that, for on-page targets ("#pricing" or "/#pricing"), scrolls to the section WITHOUT putting
 * "#pricing" in the address bar. From another page (like /privacy) it goes home first, then scrolls.
 * Anything else renders as a normal link.
 */
export function SmartLink({ href, children, ...rest }: React.AnchorHTMLAttributes<HTMLAnchorElement> & { href: string }) {
  const pathname = usePathname()
  const router = useRouter()
  const id = href.startsWith('/#') ? href.slice(2) : href.startsWith('#') && href.length > 1 ? href.slice(1) : null

  if (!id) return <a href={href} {...rest}>{children}</a>
  return (
    <a
      href={href}
      {...rest}
      onClick={(e) => {
        // let the browser handle new-tab / modified clicks
        if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return
        e.preventDefault()
        if (pathname === '/') scrollToId(id)
        else {
          try { sessionStorage.setItem(KEY, id) } catch {}
          router.push('/')
        }
      }}
    >
      {children}
    </a>
  )
}

/** Mounted on the home page: finishes a scroll that started on another page. */
export function ScrollOnArrive() {
  useEffect(() => {
    let id: string | null = null
    try { id = sessionStorage.getItem(KEY) } catch {}
    if (!id) return
    // Next resets the scroll position right after a page change, so try again a few times until we're there.
    const target = id as string
    // (The key is cleared only at the end: React dev mode runs effects twice and would otherwise lose it.)
    const timers = [150, 450, 900].map((ms, i) =>
      window.setTimeout(() => {
        const el = document.getElementById(target)
        if (el && Math.abs(el.getBoundingClientRect().top - 80) > 24) scrollToId(target, false)   // jump: the page was just opened
        if (i === 2) { try { sessionStorage.removeItem(KEY) } catch {} }
      }, ms),
    )
    return () => timers.forEach((t) => window.clearTimeout(t))
  }, [])
  return null
}
