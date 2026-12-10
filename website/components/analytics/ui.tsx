import type { ReactNode } from 'react'
import { DeltaChip } from '@/components/app/chrome'
import { NumberTick } from '@/components/app/NumberTick'

export function Panel({ title, hint, action, children, className = '', eyebrow = false }: {
  title: string
  hint?: string
  action?: ReactNode
  children: ReactNode
  className?: string
  /** Uppercase kicker used on the analytics dashboard. Account / discounts keep a sentence heading. */
  eyebrow?: boolean
}) {
  return (
    <section className={`app-surface min-w-0 rounded-[24px] p-5 ${className}`} aria-label={title}>
      <div className="mb-4 flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
        <div className="min-w-0 flex-1">
          <h2 className={eyebrow ? 'text-[13px] font-semibold tracking-[0.04em] text-ink-3 uppercase' : 'text-[15px] font-semibold tracking-[-0.01em] text-ink'}>{title}</h2>
          {hint && <p className={`${eyebrow ? 'mt-1' : 'mt-0.5'} text-[12.5px] leading-[1.5] text-pretty text-ink-3`}>{hint}</p>}
        </div>
        {action}
      </div>
      {children}
    </section>
  )
}

export function Spark({ values, color = '#ff7d1f' }: { values: number[]; color?: string }) {
  if (values.length < 2) return null
  const max = Math.max(...values, 1)
  const min = Math.min(...values, 0)
  const span = Math.max(max - min, 1)
  const w = 88
  const h = 28
  const d = values.map((v, i) => {
    const x = (i / (values.length - 1)) * w
    const y = h - ((v - min) / span) * (h - 2) - 1
    return `${i === 0 ? 'M' : 'L'}${x.toFixed(1)},${y.toFixed(1)}`
  }).join(' ')
  return (
    <svg width={w} height={h} viewBox={`0 0 ${w} ${h}`} className="block" aria-hidden="true">
      <path d={d} fill="none" stroke={color} strokeWidth="1.75" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  )
}

export function Stat({ label, value, sub, loading, accent, spark, icon, delta, tick }: {
  label: string
  value: string
  sub?: string
  loading?: boolean
  accent?: string
  spark?: number[]
  icon?: ReactNode
  delta?: { dir: 'up' | 'down' | 'flat'; text: string }
  tick?: number | null
}) {
  return (
    <div className="app-surface app-kpi relative overflow-hidden rounded-[22px] p-4">
      <span className="pointer-events-none absolute -right-8 -top-10 size-28 rounded-full opacity-40" style={{ background: `radial-gradient(circle, ${accent ?? '#ff7d1f'}33, transparent 68%)` }} aria-hidden="true" />
      <div className="relative flex items-start justify-between gap-3">
        <div className="flex min-w-0 items-center gap-2.5">
          {icon && (
            <span className="inline-grid size-9 shrink-0 place-items-center rounded-xl" style={{ background: `${accent ?? '#ff7d1f'}18`, color: accent ?? '#ff7d1f' }}>
              {icon}
            </span>
          )}
          <p className="text-[11.5px] font-semibold uppercase tracking-[0.06em] text-ink-3">{label}</p>
        </div>
        {delta && <DeltaChip dir={delta.dir} text={delta.text} />}
      </div>
      {loading ? (
        <div className="relative mt-3 h-8 w-20 animate-pulse rounded-lg bg-line" aria-hidden="true" />
      ) : (
        <p className="relative mt-3 font-mono text-[28px] font-medium leading-[1.05] tracking-[-0.04em] text-ink">
          {tick !== undefined ? <NumberTick value={tick} formatted={value} /> : value}
        </p>
      )}
      <div className="relative mt-1 flex items-end justify-between gap-3">
        {sub && !loading && <p className="min-w-0 text-[12px] leading-[1.4] text-ink-3">{sub}</p>}
        {spark && spark.length > 1 && !loading && <Spark values={spark} color={accent ?? '#ff7d1f'} />}
      </div>
    </div>
  )
}

export function Empty({ children = 'Nothing here yet for this range.' }: { children?: ReactNode }) {
  return <p className="rounded-2xl bg-wash px-4 py-6 text-center text-[13.5px] text-ink-3">{children}</p>
}

export function Skeleton({ rows = 5 }: { rows?: number }) {
  return (
    <div className="grid gap-2.5" aria-hidden="true">
      {Array.from({ length: rows }, (_, i) => <div key={i} className="h-5 animate-pulse rounded-md bg-wash" style={{ width: `${95 - ((i * 13) % 40)}%` }} />)}
    </div>
  )
}

/** Label + number rows with a proportional bar. The numbers are real text, so the bars are only decoration. */
export function BarList({ rows, format = (n: number) => n.toLocaleString('en-US'), color = 'bg-sun/20', empty, shareOf }: {
  rows: { key: string; label: ReactNode; value: number; sub?: string }[]
  format?: (n: number) => string
  color?: string
  empty?: string
  shareOf?: number
}) {
  if (rows.length === 0) return <Empty>{empty}</Empty>
  const max = Math.max(...rows.map((r) => r.value), 1)
  const whole = shareOf && shareOf > 0 ? shareOf : rows.reduce((s, r) => s + r.value, 0)
  return (
    <ul className="grid gap-1">
      {rows.map((r) => {
        const share = whole > 0 ? (r.value / whole) * 100 : 0
        const shareLabel = share >= 10 ? `${Math.round(share)}%` : `${share.toFixed(1).replace(/\.0$/, '')}%`
        return (
          <li key={r.key} className="relative flex items-center justify-between gap-3 overflow-hidden rounded-md px-2.5 py-1.5 text-[13.5px]">
            <span className={`absolute inset-y-0 left-0 rounded-md ${color}`} style={{ width: `${Math.max((r.value / max) * 100, 2)}%` }} aria-hidden="true" />
            <span className="relative min-w-0 truncate text-ink">{r.label}</span>
            <span className="relative shrink-0 font-mono text-[13px] tabular-nums text-ink-2">
              {format(r.value)}
              <span className="ml-2 text-ink-3">{r.sub ?? shareLabel}</span>
            </span>
          </li>
        )
      })}
    </ul>
  )
}

/** A scrollable table with a hidden caption for screen readers. */
export function Table({ caption, head, children, className = '' }: { caption: string; head: { label: string; right?: boolean }[]; children: ReactNode; className?: string }) {
  return (
    <div className={`-mx-1 overflow-x-auto px-1 ${className}`}>
      <table className="w-full min-w-[520px] border-collapse text-left text-[13.5px]">
        <caption className="sr-only">{caption}</caption>
        <thead>
          <tr className="border-b border-line text-[12px] font-medium text-ink-3">
            {head.map((h) => <th key={h.label} scope="col" className={`whitespace-nowrap px-2 py-2 font-medium ${h.right ? 'text-right' : ''}`}>{h.label}</th>)}
          </tr>
        </thead>
        <tbody className="divide-y divide-line/70">{children}</tbody>
      </table>
    </div>
  )
}
export const Td = ({ children, right, mono, className = '', title }: { children: ReactNode; right?: boolean; mono?: boolean; className?: string; title?: string }) => (
  <td title={title} className={`px-2 py-2 align-top ${right ? 'text-right' : ''} ${mono ? 'font-mono tabular-nums' : ''} ${className}`}>{children}</td>
)

export function ErrorBox({ title, children, onRetry }: { title: string; children?: ReactNode; onRetry?: () => void }) {
  return (
    <div role="alert" className="rounded-[20px] border border-coral/30 bg-[#fff5f4] p-5">
      <p className="text-[15px] font-semibold text-ink">{title}</p>
      {children && <div className="mt-1 text-[13.5px] leading-[1.6] text-ink-2">{children}</div>}
      {onRetry && <button type="button" onClick={onRetry} className="mt-3 inline-flex h-9 cursor-pointer items-center rounded-lg bg-ink px-4 text-[13.5px] font-medium text-white transition hover:bg-black">Try again</button>}
    </div>
  )
}

export function Pill({ children, tone = 'wash' }: { children: ReactNode; tone?: 'wash' | 'sun' | 'sky' | 'leaf' | 'grape' | 'coral' }) {
  const t = { wash: 'bg-wash text-ink-2', sun: 'bg-sun/15 text-[#b3510a]', sky: 'bg-sky/12 text-[#1d55b0]', leaf: 'bg-leaf/15 text-[#0f7a43]', grape: 'bg-grape/15 text-[#5e34b5]', coral: 'bg-coral/15 text-[#b02a2a]' }[tone]
  return <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[11.5px] font-medium ${t}`}>{children}</span>
}
