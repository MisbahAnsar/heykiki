// Dodo Payments licence endpoints (public: they need no API key).
// DODO_MODE=test  -> https://test.dodopayments.com   (test-mode products, test-mode keys)
// anything else   -> https://live.dodopayments.com
export const DODO_MODE = process.env.DODO_MODE === 'test' ? 'test' : 'live'
// DODO_BASE_URL (test mode only) points at a local mock so the full flow can be tested without a real purchase.
export const DODO_BASE =
  DODO_MODE === 'test' ? process.env.DODO_BASE_URL || 'https://test.dodopayments.com' : 'https://live.dodopayments.com'

export type DodoResult = { status: number; body: any }

export async function dodoPost(path: string, payload: unknown): Promise<DodoResult | null> {
  try {
    const res = await fetch(`${DODO_BASE}${path}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(10_000),
      cache: 'no-store',
    })
    const text = await res.text()
    let body: any = null
    try { body = text ? JSON.parse(text) : null } catch { body = null }
    return { status: res.status, body }
  } catch {
    return null
  }
}

/** Light input checks shared by the licence routes. */
export function cleanKey(v: unknown): string | null {
  if (typeof v !== 'string') return null
  const k = v.trim()
  return k.length >= 8 && k.length <= 128 && !/\s/.test(k) ? k : null
}
export function cleanText(v: unknown, max: number): string | null {
  if (typeof v !== 'string') return null
  const t = v.trim()
  return t.length >= 1 && t.length <= max ? t : null
}
