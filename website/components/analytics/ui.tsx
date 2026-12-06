import type { ReactNode } from 'react'

export function Panel({ title, hint, action, children, className = '' }: { title: string; hint?: string; action?: ReactNode; children: ReactNode; className?: string }) {
  return (
    <section className={`min-w-0 rounded-[22px] border border-line bg-white p-5 ${className}`} aria-label={title}>
      <div className="mb-4 flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
        <div className="min-w-0 flex-1">
          <h2 className="text-[15px] font-semibold tracking-[-0.01em] text-ink">{title}</h2>
          {hint && <p className="mt-0.5 text-[12.5px] leading-[1.5] text-pretty text-ink-3">{hint}</p>}
        </div>
        {action}
      </div>
      {children}
    </section>
  )
}

export function Stat({ label, value, sub, loading }: { label: string; value: string; sub?: string; loading?: boolean }) {
  return (
    <div className="rounded-[20px] bg-wash p-4">
      <p className="text-[12.5px] font-medium text-ink-3">{label}</p>
      {loading ? <div className="mt-2 h-8 w-20 animate-pulse rounded-lg bg-line" aria-hidden="true" /> : <p className="mt-1 font-mono text-[28px] font-medium leading-[1.15] tracking-[-0.03em] text-ink tabular-nums">{value}</p>}
      {sub && !loading && <p className="mt-0.5 text-[12px] text-ink-3">{sub}</p>}
    </div>
  )
}

export function Empty({ children = 'nothing here yet for this range.' }: { children?: ReactNode }) {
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
export function BarList({ rows, format = (n: number) => n.toLocaleString('en-US'), color = 'bg-sun/25', empty }: {
  rows: { key: string; label: ReactNode; value: number; sub?: string }[]
  format?: (n: number) => string
  color?: string
  empty?: string
}) {
  if (rows.length === 0) return <Empty>{empty}</Empty>
  const max = Math.max(...rows.map((r) => r.value), 1)
  return (
    <ul className="grid gap-1.5">
      {rows.map((r) => (
        <li key={r.key} className="relative flex items-center justify-between gap-3 overflow-hidden rounded-lg px-2.5 py-1.5 text-[13.5px]">
          <span className={`absolute inset-y-0 left-0 rounded-lg ${color}`} style={{ width: `${Math.max((r.value / max) * 100, 2)}%` }} aria-hidden="true" />
          <span className="relative min-w-0 truncate text-ink">{r.label}</span>
          <span className="relative shrink-0 font-mono text-[13px] tabular-nums text-ink-2">{format(r.value)}{r.sub && <span className="ml-2 text-ink-3">{r.sub}</span>}</span>
        </li>
      ))}
    </ul>
  )
}

/** A scrollable table with a hidden caption for screen readers. */
export function Table({ caption, head, children, className = '' }: { caption: string; head: { label: string; right?: boolean }[]; children: ReactNode; className?: string }) {
  return (
    <div className={`-mx-1 overflow-x-auto px-1 ${className}`}>
      <table className="w-full min-w-[420px] border-collapse text-left text-[13.5px]">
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
export const Td = ({ children, right, mono, className = '' }: { children: ReactNode; right?: boolean; mono?: boolean; className?: string }) => (
  <td className={`px-2 py-2 align-top ${right ? 'text-right' : ''} ${mono ? 'font-mono tabular-nums' : ''} ${className}`}>{children}</td>
)

export function ErrorBox({ title, children, onRetry }: { title: string; children?: ReactNode; onRetry?: () => void }) {
  return (
    <div role="alert" className="rounded-[20px] border border-coral/30 bg-[#fff5f4] p-5">
      <p className="text-[15px] font-semibold text-ink">{title}</p>
      {children && <div className="mt-1 text-[13.5px] leading-[1.6] text-ink-2">{children}</div>}
      {onRetry && <button type="button" onClick={onRetry} className="mt-3 inline-flex h-9 cursor-pointer items-center rounded-full bg-ink px-4 text-[13.5px] font-medium text-white transition hover:bg-black">try again</button>}
    </div>
  )
}

export function Pill({ children, tone = 'wash' }: { children: ReactNode; tone?: 'wash' | 'sun' | 'sky' | 'leaf' | 'grape' | 'coral' }) {
  const t = { wash: 'bg-wash text-ink-2', sun: 'bg-sun/15 text-[#b3510a]', sky: 'bg-sky/12 text-[#1d55b0]', leaf: 'bg-leaf/15 text-[#0f7a43]', grape: 'bg-grape/15 text-[#5e34b5]', coral: 'bg-coral/15 text-[#b02a2a]' }[tone]
  return <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[11.5px] font-medium ${t}`}>{children}</span>
}
