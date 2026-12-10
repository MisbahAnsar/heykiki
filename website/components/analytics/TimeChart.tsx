'use client'

import { useEffect, useId, useMemo, useRef, useState } from 'react'
import { bucketLabel, fmtInt, niceTicks } from '@/lib/analytics/format'

export type ChartPoint = { t: string; v: number }

/**
 * Hand-built SVG area chart (no chart library). Hover or use ← → / Home / End to read a value; the same numbers are also
 * available as a table (see "View as a table" under the chart) for screen readers.
 */
export function TimeChart({ points, bucket, label, color = '#ff7d1f' }: { points: ChartPoint[]; bucket: 'hour' | 'day'; label: string; color?: string }) {
  const wrap = useRef<HTMLDivElement>(null)
  const [w, setW] = useState(640)
  const [active, setActive] = useState<number | null>(null)
  const gid = useId().replace(/:/g, '')
  const H = 288
  const pad = { l: 48, r: 16, t: 16, b: 32 }

  useEffect(() => {
    const el = wrap.current
    if (!el) return
    const ro = new ResizeObserver(() => setW(Math.max(280, Math.round(el.clientWidth))))
    ro.observe(el)
    setW(Math.max(280, Math.round(el.clientWidth)))
    return () => ro.disconnect()
  }, [])

  const max = Math.max(0, ...points.map((p) => p.v))
  const ticks = useMemo(() => niceTicks(max), [max])
  const top = ticks[ticks.length - 1] || 1
  const iw = w - pad.l - pad.r
  const ih = H - pad.t - pad.b
  const x = (i: number) => pad.l + (points.length <= 1 ? iw / 2 : (i / (points.length - 1)) * iw)
  const y = (v: number) => pad.t + ih - (v / top) * ih
  const line = points.map((p, i) => `${i === 0 ? 'M' : 'L'}${x(i).toFixed(1)},${y(p.v).toFixed(1)}`).join(' ')
  const area = points.length ? `${line} L${x(points.length - 1).toFixed(1)},${(pad.t + ih).toFixed(1)} L${x(0).toFixed(1)},${(pad.t + ih).toFixed(1)} Z` : ''
  const every = Math.max(1, Math.ceil(points.length / Math.max(2, Math.floor(iw / 76))))

  const move = (clientX: number) => {
    const r = wrap.current?.getBoundingClientRect()
    if (!r || points.length === 0) return
    const rel = (clientX - r.left - pad.l) / iw
    setActive(Math.min(points.length - 1, Math.max(0, Math.round(rel * (points.length - 1)))))
  }
  const ap = active !== null ? points[active] : null
  const total = points.reduce((s, p) => s + p.v, 0)
  const latest = points.at(-1)

  return (
    <div>
      <div className="mb-3 flex flex-wrap items-baseline justify-between gap-2 text-[13px]">
        <p className="font-mono text-[22px] font-medium tabular-nums tracking-[-0.03em] text-ink">
          {fmtInt(ap ? ap.v : total)}
          <span className="ml-2 text-[12.5px] font-sans font-medium tracking-normal text-ink-3">
            {ap ? `${bucketLabel(ap.t, bucket, true)}` : `total ${label.toLowerCase()}`}
          </span>
        </p>
        {latest && !ap && (
          <p className="font-mono text-[12.5px] tabular-nums text-ink-3">
            Latest {bucketLabel(latest.t, bucket)} · {fmtInt(latest.v)}
          </p>
        )}
      </div>
      <div
        ref={wrap}
        data-chart
        className="relative cursor-crosshair select-none rounded-xl outline-offset-2"
        tabIndex={0}
        role="group"
        aria-roledescription="chart"
        aria-label={`${label} over time. Use the left and right arrow keys to read each point.`}
        onPointerMove={(e) => move(e.clientX)}
        onPointerLeave={() => setActive(null)}
        onBlur={() => setActive(null)}
        onKeyDown={(e) => {
          if (points.length === 0) return
          const last = points.length - 1
          const cur = active ?? (e.key === 'ArrowLeft' ? last + 1 : -1)
          if (e.key === 'ArrowRight') setActive(Math.min(last, cur + 1))
          else if (e.key === 'ArrowLeft') setActive(Math.max(0, cur - 1))
          else if (e.key === 'Home') setActive(0)
          else if (e.key === 'End') setActive(last)
          else if (e.key === 'Escape') setActive(null)
          else return
          e.preventDefault()
        }}
      >
        <svg width={w} height={H} viewBox={`0 0 ${w} ${H}`} className="block" aria-hidden="true">
          <defs>
            <linearGradient id={gid} x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor={color} stopOpacity="0.34" />
              <stop offset="100%" stopColor={color} stopOpacity="0" />
            </linearGradient>
          </defs>
          {ticks.map((t) => (
            <g key={t}>
              <line x1={pad.l} x2={w - pad.r} y1={y(t)} y2={y(t)} stroke="#ecece8" strokeWidth="1" />
              <text x={pad.l - 8} y={y(t) + 4} textAnchor="end" fontSize="11" fill="#6b6b74" fontFamily="var(--font-geist-mono), monospace">{fmtInt(t)}</text>
            </g>
          ))}
          {points.map((p, i) => i % every === 0 && (
            <text key={p.t} x={x(i)} y={H - 8} textAnchor="middle" fontSize="11" fill="#6b6b74">{bucketLabel(p.t, bucket)}</text>
          ))}
          {area && <path d={area} fill={`url(#${gid})`} />}
          {line && <path d={line} fill="none" stroke={color} strokeWidth="2" strokeLinejoin="round" strokeLinecap="round" />}
          {points.length === 1 && <circle cx={x(0)} cy={y(points[0].v)} r="3.5" fill={color} />}
          {active !== null && ap && (
            <g>
              <line x1={x(active)} x2={x(active)} y1={pad.t} y2={pad.t + ih} stroke="#131316" strokeOpacity="0.25" strokeDasharray="3 3" />
              <circle cx={x(active)} cy={y(ap.v)} r="5" fill="#fff" stroke={color} strokeWidth="2.5" />
            </g>
          )}
        </svg>
        {ap && active !== null && (
          <div
            className="pointer-events-none absolute z-10 -translate-x-1/2 rounded-xl bg-ink px-3 py-2 text-[12px] leading-[1.4] text-white shadow-lg"
            style={{ left: Math.min(Math.max(x(active), 70), w - 70), top: Math.max(y(ap.v) - 62, 0) }}
          >
            <span className="block text-white/70">{bucketLabel(ap.t, bucket, true)}</span>
            <span className="font-mono tabular-nums">{fmtInt(ap.v)}</span> {label}
          </div>
        )}
        <p className="sr-only" aria-live="polite">{ap ? `${bucketLabel(ap.t, bucket, true)}: ${ap.v} ${label.toLowerCase()}` : ''}</p>
      </div>
      <details className="mt-3 text-[13px] text-ink-2">
        <summary className="inline cursor-pointer rounded-md font-medium text-ink underline decoration-line underline-offset-4">View as a table</summary>
        <div className="mt-2 max-h-64 overflow-auto rounded-xl border border-line">
          <table className="w-full text-left text-[13px]">
            <caption className="sr-only">{label} over time</caption>
            <thead className="sticky top-0 bg-wash text-[12px] text-ink-3"><tr><th scope="col" className="px-3 py-1.5 font-medium">{bucket === 'hour' ? 'Hour' : 'Day'}</th><th scope="col" className="px-3 py-1.5 text-right font-medium">{label}</th></tr></thead>
            <tbody className="divide-y divide-line/70">
              {points.map((p) => <tr key={p.t}><td className="px-3 py-1">{bucketLabel(p.t, bucket, true)}</td><td className="px-3 py-1 text-right font-mono tabular-nums">{fmtInt(p.v)}</td></tr>)}
            </tbody>
          </table>
        </div>
      </details>
    </div>
  )
}
