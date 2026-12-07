// Browser side of website analytics. Loaded lazily (a separate small chunk) after the page is interactive, so it never
// delays rendering. No cookies, no third parties, no fingerprinting, no text from the page: only a random per-tab id in
// sessionStorage, the page path, and clicks on elements the site itself marked with data-track="group:name".
import { parseUtm } from './sanitize.ts'
import { idFromBytes, touchSession, type SessionState } from './session.ts'

type Ev = {
  type: string
  path: string
  name?: string
  value?: number
  detail?: string
  referrer?: string
  utm_source?: string | null
  utm_medium?: string | null
  utm_campaign?: string | null
  signin_return?: true
}

const ENDPOINT = '/api/collect'
const FLUSH_MS = 4000
const MAX_QUEUE = 10
const SCROLL_STEPS = [25, 50, 75, 100]

let started = false
let disabled = false
let memory: SessionState | null = null
let queue: Ev[] = []
let timer = 0
let firstLoad = true

let path = ''
let visibleSince = 0
let visibleMs = 0
let leaveSent = true
let seenScroll = new Set<number>()
let seenSection = new Set<string>()
let errorCount = 0
let io: IntersectionObserver | null = null

const untracked = (p: string) =>
  p === '/analytics' || p.startsWith('/analytics/') ||
  p === '/admin' || p.startsWith('/admin/') ||
  p.startsWith('/api/')

/** Do Not Track, Global Privacy Control, automation, or the owner's own "don't count this browser" switch. */
function optedOut(): boolean {
  const n = navigator as Navigator & { globalPrivacyControl?: boolean; msDoNotTrack?: string }
  const w = window as Window & { doNotTrack?: string }
  const dnt = [n.doNotTrack, w.doNotTrack, n.msDoNotTrack]
  if (dnt.some((v) => v === '1' || v === 'yes')) return true
  if (n.globalPrivacyControl === true) return true
  if (n.webdriver) return true
  try { if (localStorage.getItem('hk-no-track') === '1') return true } catch { /* storage blocked: not opted out */ }
  return false
}

function session(): SessionState {
  let store: Storage | null = null
  try { store = window.sessionStorage } catch { /* blocked: keep the id in memory for this page load */ }
  memory = touchSession(store, Date.now(), () => idFromBytes(crypto.getRandomValues(new Uint8Array(20))), memory)
  return memory
}

function send(events: Ev[]) {
  if (events.length === 0) return
  const body = JSON.stringify({ sid: session().id, events })
  try {
    if (navigator.sendBeacon?.(ENDPOINT, new Blob([body], { type: 'text/plain' }))) return
  } catch { /* fall through to fetch */ }
  try {
    void fetch(ENDPOINT, { method: 'POST', body, keepalive: true, credentials: 'same-origin', headers: { 'content-type': 'text/plain' } }).catch(() => {})
  } catch { /* analytics must never break the page */ }
}

function flush() {
  window.clearTimeout(timer)
  timer = 0
  const batch = queue
  queue = []
  for (let i = 0; i < batch.length; i += 20) send(batch.slice(i, i + 20))
}

function enqueue(ev: Ev, now = false) {
  if (disabled) return
  queue.push(ev)
  if (now || queue.length >= MAX_QUEUE) flush()
  else if (!timer) timer = window.setTimeout(flush, FLUSH_MS)
}

function pauseClock() {
  if (visibleSince) { visibleMs += Date.now() - visibleSince; visibleSince = 0 }
}

/** One `leave` per page view: seconds the page was visible, until the visitor left it or first switched away. */
function sendLeave() {
  pauseClock()
  if (leaveSent || !path) return
  leaveSent = true
  const seconds = Math.round(visibleMs / 1000)
  if (seconds >= 1) enqueue({ type: 'leave', path, value: Math.min(seconds, 1800) })
}

function onScroll() {
  const doc = document.documentElement
  const total = doc.scrollHeight
  const view = window.innerHeight
  if (total < view * 1.2) return                                   // the page doesn't scroll: nothing to measure
  const pct = Math.round(((window.scrollY + view) / total) * 100)
  for (const s of SCROLL_STEPS) {
    if (pct >= (s === 100 ? 98 : s) && !seenScroll.has(s)) {
      seenScroll.add(s)
      enqueue({ type: 'scroll', path, value: s })
    }
  }
}
let raf = 0
const onScrollThrottled = () => { if (!raf) raf = requestAnimationFrame(() => { raf = 0; onScroll() }) }

function watchSections() {
  io?.disconnect()
  if (!('IntersectionObserver' in window)) return
  io = new IntersectionObserver((entries) => {
    for (const e of entries) {
      const name = (e.target as HTMLElement).dataset.trackSection
      if (e.isIntersecting && name && !seenSection.has(name)) {
        seenSection.add(name)
        enqueue({ type: 'section', path, name })
        io?.unobserve(e.target)
      }
    }
  }, { threshold: 0.3 })
  document.querySelectorAll('[data-track-section]').forEach((el) => io?.observe(el))
}

function onClick(e: MouseEvent) {
  if (disabled || e.button !== 0) return
  const target = e.target as Element | null
  const el = target?.closest?.('[data-track]') as HTMLElement | null
  const name = el?.dataset.track
  if (!el || !name) return
  // FAQ rows: count opening, not closing (at click time `open` still has the old value)
  if (el.tagName === 'SUMMARY' && (el.parentElement as HTMLDetailsElement | null)?.open) return

  if (name.startsWith('signout:')) { enqueue({ type: 'signout', path }, true); return }
  if (name.startsWith('signin:')) {
    try { sessionStorage.setItem('hk-si', '1') } catch { /* fine: the sign-in just won't be matched to this session */ }
    enqueue({ type: 'signin_start', path }, true)
    return
  }
  let detail: string | undefined
  const href = el instanceof HTMLAnchorElement ? el.href : ''
  if (href) {
    try {
      const u = new URL(href)
      if ((u.protocol === 'http:' || u.protocol === 'https:') && u.origin !== location.origin) detail = u.hostname.replace(/^www\./, '')
    } catch { /* ignore */ }
  }
  // downloads, checkout and outside links may leave the page: send right away
  enqueue({ type: 'click', path, name, detail }, /^(download|checkout|external)/.test(name))
}

function onError(e: ErrorEvent) {
  if (errorCount >= 5 || e.target !== window) return                // resource errors are noise; cap per page load
  if (/extension:\/\//.test(e.filename || '')) return                // browser extensions are not our bug
  errorCount++
  enqueue({ type: 'error', path, name: 'error', detail: (e.message || 'error').slice(0, 300) })
}
function onRejection(e: PromiseRejectionEvent) {
  if (errorCount >= 5) return
  errorCount++
  const r = e.reason
  enqueue({ type: 'error', path, name: 'unhandledrejection', detail: String(r instanceof Error ? r.message : r ?? 'rejection').slice(0, 300) })
}

function onVisibility() {
  if (document.visibilityState === 'hidden') { sendLeave(); flush() }
  else if (!visibleSince) visibleSince = Date.now()
}

function init() {
  started = true
  disabled = optedOut()
  if (disabled) return
  document.addEventListener('click', onClick, { capture: true, passive: true })
  window.addEventListener('scroll', onScrollThrottled, { passive: true })
  window.addEventListener('error', onError)
  window.addEventListener('unhandledrejection', onRejection)
  document.addEventListener('visibilitychange', onVisibility)
  window.addEventListener('pagehide', () => { sendLeave(); flush() })
}

/** Called on first load and on every client-side navigation. */
export function pageview(pathname: string) {
  if (!started) init()
  if (disabled) return
  if (pathname !== path) sendLeave()                                // close the previous page first
  if (untracked(pathname)) { path = ''; return }
  path = pathname
  visibleMs = 0
  visibleSince = document.visibilityState === 'visible' ? Date.now() : 0
  leaveSent = false
  seenScroll = new Set()
  seenSection = new Set()

  const ev: Ev = { type: 'pageview', path: pathname, ...parseUtm(location.search) }
  if (firstLoad && document.referrer) ev.referrer = document.referrer      // only a real arrival from another site, never in-site navigation
  firstLoad = false
  try {
    if (sessionStorage.getItem('hk-si') === '1' && pathname !== '/login') { ev.signin_return = true; sessionStorage.removeItem('hk-si') }
  } catch { /* ignore */ }
  enqueue(ev)
  window.setTimeout(() => { watchSections(); onScroll() }, 400)
}
