// Display helpers for the dashboard (pure, so they can be tested).
import type { ActivityRow } from './types.ts'

/** "1 session" / "2 sessions". */
export const plural = (n: number, one: string, many = `${one}s`): string => `${fmtInt(n)} ${n === 1 ? one : many}`

export const fmtInt = (n: number | null | undefined): string => (n === null || n === undefined ? '–' : Math.round(n).toLocaleString('en-US'))

/** 0.1234 → "12.3%". No visits → "–" (a rate of nothing is not 0%). */
export function fmtRate(part: number, whole: number): string {
  if (!whole || whole <= 0) return '–'
  const r = Math.min(part / whole, 1) * 100
  return r >= 10 ? `${Math.round(r)}%` : `${r.toFixed(1).replace(/\.0$/, '')}%`
}

/** 75 → "1m 15s". */
export function fmtDuration(seconds: number | null | undefined): string {
  if (seconds === null || seconds === undefined) return '–'
  const s = Math.max(0, Math.round(seconds))
  if (s < 60) return `${s}s`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m ${String(s % 60).padStart(2, '0')}s`
  return `${Math.floor(m / 60)}h ${String(m % 60).padStart(2, '0')}m`
}

/** "just now", "5 min ago", "3 h ago", "2 d ago", else a date. */
export function fmtAgo(iso: string, now = Date.now()): string {
  const t = Date.parse(iso)
  if (!Number.isFinite(t)) return ''
  const s = Math.round((now - t) / 1000)
  if (s < 45) return 'just now'
  if (s < 3600) return `${Math.max(1, Math.round(s / 60))} min ago`
  if (s < 86_400) return `${Math.round(s / 3600)} h ago`
  if (s < 7 * 86_400) return `${Math.round(s / 86_400)} d ago`
  return new Date(t).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
}

/** A country code as a flag emoji ("IN" → 🇮🇳); anything else → a globe. */
export function flag(code: string | null | undefined): string {
  if (!code || !/^[A-Z]{2}$/.test(code)) return '🌐'
  return String.fromCodePoint(...[...code].map((c) => 0x1f1e6 + c.charCodeAt(0) - 65))
}

const GROUPS: Record<string, string> = {
  download: 'download', checkout: 'get pro', nav: 'navigation', faq: 'faq', external: 'outside link', contact: 'contact', legal: 'legal', copy: 'copy',
  signin: 'sign-in', signout: 'sign-out',
}

/** "download:hero" → { group: "download", label: "hero" }. Pseudo names (signin_start …) keep their own label. */
export function clickLabel(name: string): { group: string; label: string; kind: string } {
  const i = name.indexOf(':')
  if (i < 0) {
    const pretty: Record<string, string> = { signin_start: 'sign-in started', signin_complete: 'sign-in completed', signout: 'signed out' }
    return { group: 'account', label: pretty[name] ?? name, kind: 'account' }
  }
  const kind = name.slice(0, i)
  return { group: GROUPS[kind] ?? kind, label: name.slice(i + 1).replace(/-/g, ' '), kind }
}

/** One plain sentence for the activity feed / timeline. */
export function describe(e: Pick<ActivityRow, 'type' | 'name' | 'path' | 'detail' | 'value'>): string {
  const at = e.path ? ` on ${e.path}` : ''
  switch (e.type) {
    case 'pageview': return `viewed ${e.path ?? '/'}`
    case 'section': return `reached the ${e.name ?? ''} section${at}`
    case 'click': {
      const c = clickLabel(e.name ?? '')
      if (c.kind === 'faq') return `opened faq “${c.label}”`
      if (c.kind === 'download') return `clicked download (${c.label})`
      if (c.kind === 'checkout') return `clicked get pro (${c.label})`
      if (c.kind === 'external') return `opened an outside link: ${e.detail ?? c.label}`
      return `clicked ${c.group}: ${c.label}${at}`
    }
    case 'signin_start': return 'started google sign-in'
    case 'signin_complete': return 'signed in'
    case 'signout': return 'signed out'
    case 'error': return `browser error${e.detail ? `: ${e.detail}` : ''}${at}`
    case 'scroll': return `scrolled ${e.value ?? ''}%${at}`
    case 'leave': return `left${at} after ${fmtDuration(e.value)}`
  }
}

/** y-axis tick values: 0 … a "nice" max, about `count` steps. */
export function niceTicks(max: number, count = 4): number[] {
  if (!(max > 0)) return [0, 1]
  const raw = max / count
  const pow = 10 ** Math.floor(Math.log10(raw))
  const f = raw / pow
  const step = (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * pow
  const top = Math.ceil(max / step) * step
  const out: number[] = []
  for (let v = 0; v <= top + step / 1000; v += step) out.push(Math.round(v * 1e6) / 1e6)
  return out
}

/** "2026-12-06T14:00" → a short axis label. Hour buckets show the hour, day buckets the date. */
export function bucketLabel(t: string, bucket: 'hour' | 'day', long = false): string {
  const d = new Date(t + ':00Z')   // the label is wall-clock time, so format it as UTC to avoid shifting it
  if (bucket === 'hour') return d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: 'UTC' }) + (long ? ' · ' + d.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', timeZone: 'UTC' }) : '')
  return d.toLocaleDateString('en-GB', long ? { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' } : { day: 'numeric', month: 'short', timeZone: 'UTC' })
}
