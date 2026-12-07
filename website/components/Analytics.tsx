'use client'

import { useEffect } from 'react'
import { usePathname } from 'next/navigation'

/**
 * Privacy-friendly first-party analytics (see /privacy). Renders nothing. The tracking code is a separate chunk that is loaded
 * a moment after the page has loaded, and it does nothing at all for visitors who send Do Not Track / Global Privacy Control.
 * It never runs on the owner dashboard.
 */
export function Analytics() {
  const pathname = usePathname()
  useEffect(() => {
    if (pathname === '/analytics' || pathname.startsWith('/analytics/') || pathname === '/admin' || pathname.startsWith('/admin/')) return
    const run = () => { import('@/lib/analytics/client').then((m) => m.pageview(pathname)).catch(() => {}) }
    // a moment after the page is up, so it never competes with rendering
    const t = window.setTimeout(run, 600)
    return () => window.clearTimeout(t)
  }, [pathname])
  return null
}
