// Visitor session handling for the browser: a random id kept in sessionStorage (no cookie), renewed after 30 minutes idle.
// Pure (storage and clock are passed in) so it can be tested.

export const SESSION_IDLE_MS = 30 * 60 * 1000
export type SessionState = { id: string; last: number }

export type Store = { getItem(k: string): string | null; setItem(k: string, v: string): void }

const KEY = 'hk-sid'

/** 20 random lower-case letters/digits from `bytes` (crypto.getRandomValues in the browser). */
export function idFromBytes(bytes: ArrayLike<number>): string {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789'
  let s = ''
  for (let i = 0; i < 20; i++) s += alphabet[bytes[i % bytes.length] % alphabet.length]
  return s
}

export function readSession(store: Store | null): SessionState | null {
  try {
    const raw = store?.getItem(KEY)
    if (!raw) return null
    const [id, last] = raw.split('.')
    const t = Number(last)
    if (!/^[a-z0-9]{16,40}$/.test(id) || !Number.isFinite(t)) return null
    return { id, last: t }
  } catch {
    return null
  }
}

/** Current session id: reuse the stored one while the visitor has been active in the last 30 min, else make a new one. */
export function touchSession(store: Store | null, now: number, newId: () => string, memory: SessionState | null = null): SessionState {
  const cur = readSession(store) ?? memory
  const next: SessionState = cur && now - cur.last < SESSION_IDLE_MS && now >= cur.last ? { id: cur.id, last: now } : { id: newId(), last: now }
  try { store?.setItem(KEY, `${next.id}.${next.last}`) } catch { /* storage blocked: the caller keeps `next` in memory */ }
  return next
}
