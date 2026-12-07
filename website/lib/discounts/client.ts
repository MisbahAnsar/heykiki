import 'server-only'
import { DODO_BASE, DODO_MODE } from '../dodo'
import { dodoErrorMessage, MISSING_KEY_MESSAGE } from './errors.ts'

export type DodoCall = { ok: true; status: number; body: unknown } | { ok: false; status: number; error: string }

function apiKey(): string | null {
  const k = process.env.DODO_API_KEY?.trim()
  return k || null
}

export function dodoKeyConfigured(): boolean {
  return apiKey() !== null
}

export function dodoModeLabel(): 'TEST' | 'LIVE' {
  return DODO_MODE === 'test' ? 'TEST' : 'LIVE'
}

export function logDiscountAction(fields: {
  action: 'create' | 'delete'
  email: string
  code: string | null
  ok: boolean
  discount_id?: string
}) {
  console.info(JSON.stringify({
    src: 'discounts',
    at: new Date().toISOString(),
    action: fields.action,
    email: fields.email,
    code: fields.code,
    ok: fields.ok,
    ...(fields.discount_id ? { discount_id: fields.discount_id } : {}),
  }))
}

/** Authenticated Dodo call. The API key is only used as a Bearer header and is never logged or returned. */
export async function dodoDiscounts(method: 'GET' | 'POST' | 'DELETE', path: string, body?: unknown): Promise<DodoCall> {
  const key = apiKey()
  if (!key) return { ok: false, status: 503, error: MISSING_KEY_MESSAGE }
  try {
    const res = await fetch(`${DODO_BASE}${path}`, {
      method,
      headers: {
        authorization: `Bearer ${key}`,
        ...(body !== undefined ? { 'content-type': 'application/json' } : {}),
        accept: 'application/json',
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(15_000),
      cache: 'no-store',
    })
    const text = await res.text()
    let parsed: unknown = null
    if (text) {
      try { parsed = JSON.parse(text) } catch { parsed = { message: text.slice(0, 400) } }
    }
    if (res.status === 204) return { ok: true, status: 204, body: null }
    if (!res.ok) return { ok: false, status: res.status, error: dodoErrorMessage(res.status, parsed) }
    return { ok: true, status: res.status, body: parsed }
  } catch {
    return { ok: false, status: 502, error: 'Dodo is unreachable' }
  }
}
