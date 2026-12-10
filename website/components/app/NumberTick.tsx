'use client'

import { useEffect, useRef, useState } from 'react'

/** Magic UI–style count-up for KPI numbers. Falls back to the formatted string immediately if reduced motion. */
export function NumberTick({ value, formatted }: { value: number | null | undefined; formatted: string }) {
  const [shown, setShown] = useState(formatted)
  const from = useRef(0)

  useEffect(() => {
    if (value === null || value === undefined || !Number.isFinite(value)) {
      setShown(formatted)
      return
    }
    const reduce = typeof window !== 'undefined' && window.matchMedia('(prefers-reduced-motion: reduce)').matches
    if (reduce) {
      setShown(formatted)
      from.current = value
      return
    }
    const start = from.current
    const end = value
    const t0 = performance.now()
    const dur = 700
    let raf = 0
    const tick = (now: number) => {
      const p = Math.min(1, (now - t0) / dur)
      const eased = 1 - (1 - p) ** 3
      const n = start + (end - start) * eased
      setShown(Math.round(n).toLocaleString('en-US'))
      if (p < 1) raf = requestAnimationFrame(tick)
      else from.current = end
    }
    raf = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(raf)
  }, [value, formatted])

  return <span className="tabular-nums">{shown}</span>
}
