import { asFiniteNumber, dollarsToCents, isUnlimitedHundredPercent, percentageToBasisPoints } from './amount.ts'

const CODE_RE = /^[A-Za-z0-9_-]{3,16}$/
const PRODUCT_RE = /^pdt_[A-Za-z0-9]+$/
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/
const DISCOUNT_ID_RE = /^dsc_[A-Za-z0-9]+$/

export type DiscountType = 'percentage' | 'flat'

export type CreateDiscountPayload = {
  type: DiscountType
  amount: number
  name: string
  code?: string
  expires_at?: string
  usage_limit?: number
  per_customer_usage_limit?: number
  subscription_cycles?: number
  restricted_to?: string[]
  currency_options?: {
    currency: string
    is_default: boolean
    max_amount_possible: number
    minimum_subtotal: number
  }[]
}

export type ParsedCreate =
  | { ok: true; payload: CreateDiscountPayload; code: string | null; warnUnlimitedHundred: boolean }
  | { ok: false; error: string }

function str(v: unknown, max: number): string | null {
  if (typeof v !== 'string') return null
  const t = v.trim()
  return t && t.length <= max ? t : null
}

function optionalInt(v: unknown, label: string): { ok: true; value: number | undefined } | { ok: false; error: string } {
  if (v === null || v === undefined || v === '') return { ok: true, value: undefined }
  const n = asFiniteNumber(v)
  if (n === null || !Number.isInteger(n) || n < 1) return { ok: false, error: `${label} must be a whole number of at least 1` }
  return { ok: true, value: n }
}

function products(
  v: unknown,
  fallback: string,
  allowed?: readonly string[],
): string[] | null | { error: string } {
  let ids: string[] | null
  if (v === null || v === undefined || v === '') {
    ids = fallback ? [fallback] : null
  } else {
    const parts = Array.isArray(v)
      ? v.map((p) => (typeof p === 'string' ? p.trim() : ''))
      : typeof v === 'string'
        ? v.split(/[\s,]+/).map((p) => p.trim())
        : null
    if (!parts) return { error: 'restrict to products must be a product id or a list of ids' }
    ids = [...new Set(parts.filter(Boolean))]
    if (ids.length === 0) ids = fallback ? [fallback] : null
    else {
      for (const id of ids) {
        if (!PRODUCT_RE.test(id)) return { error: `invalid product id: ${id}` }
      }
    }
  }
  if (allowed && allowed.length > 0) {
    if (!ids?.length) return { error: 'pick at least one plan' }
    const allow = new Set(allowed)
    for (const id of ids) {
      if (!allow.has(id)) return { error: `unknown plan product: ${id}` }
    }
  }
  return ids
}

function expiresAt(v: unknown): { ok: true; value: string | undefined } | { ok: false; error: string } {
  if (v === null || v === undefined || v === '') return { ok: true, value: undefined }
  if (typeof v !== 'string') return { ok: false, error: 'expiry date is invalid' }
  const t = v.trim()
  if (DATE_RE.test(t)) {
    const iso = new Date(`${t}T23:59:59.000Z`)
    if (Number.isNaN(iso.getTime())) return { ok: false, error: 'expiry date is invalid' }
    return { ok: true, value: iso.toISOString() }
  }
  const iso = new Date(t)
  if (Number.isNaN(iso.getTime())) return { ok: false, error: 'expiry date is invalid' }
  return { ok: true, value: iso.toISOString() }
}

export function parseCreateBody(
  body: unknown,
  defaultProductId: string,
  allowedProductIds?: readonly string[],
): ParsedCreate {
  if (!body || typeof body !== 'object') return { ok: false, error: 'invalid request' }
  const b = body as Record<string, unknown>

  const name = str(b.name, 80)
  if (!name) return { ok: false, error: 'name is required' }

  const type = b.type === 'percentage' || b.type === 'flat' ? b.type : null
  if (!type) return { ok: false, error: 'type must be percentage or flat' }

  let code: string | undefined
  const codeRaw = typeof b.code === 'string' ? b.code.trim() : b.code
  if (codeRaw !== null && codeRaw !== undefined && codeRaw !== '') {
    const raw = str(typeof codeRaw === 'string' ? codeRaw : String(codeRaw), 16)
    if (!raw || !CODE_RE.test(raw)) return { ok: false, error: 'code must be 3–16 letters, numbers, _ or - (or blank to let Dodo generate one)' }
    code = raw.toUpperCase()
  }

  const usage = optionalInt(b.usage_limit, 'usage limit')
  if (!usage.ok) return usage
  const perCustomer = optionalInt(b.per_customer_usage_limit, 'per-customer usage limit')
  if (!perCustomer.ok) return perCustomer
  if (usage.value !== undefined && perCustomer.value !== undefined && perCustomer.value > usage.value) {
    return { ok: false, error: 'per-customer usage limit must be less than or equal to the usage limit' }
  }
  const cycles = optionalInt(b.subscription_cycles, 'subscription cycle limit')
  if (!cycles.ok) return cycles

  const expiry = expiresAt(b.expires_at)
  if (!expiry.ok) return expiry

  const restricted = products(b.restricted_to, defaultProductId, allowedProductIds)
  if (restricted && 'error' in restricted) return { ok: false, error: restricted.error }

  const payload: CreateDiscountPayload = { type, amount: 0, name }
  if (code) payload.code = code
  if (expiry.value) payload.expires_at = expiry.value
  if (usage.value !== undefined) payload.usage_limit = usage.value
  if (perCustomer.value !== undefined) payload.per_customer_usage_limit = perCustomer.value
  if (cycles.value !== undefined) payload.subscription_cycles = cycles.value
  if (restricted) payload.restricted_to = restricted

  if (type === 'percentage') {
    const amount = percentageToBasisPoints(b.amount)
    if (amount === null) return { ok: false, error: 'amount must be a percent from 0.01 to 100 (100 means 100%)' }
    payload.amount = amount
  } else {
    const cents = dollarsToCents(b.amount)
    if (cents === null) return { ok: false, error: 'amount must be a positive dollar value (5 means $5.00)' }
    payload.amount = cents
    payload.currency_options = [{
      currency: 'USD',
      is_default: true,
      max_amount_possible: cents,
      minimum_subtotal: 0,
    }]
  }

  return {
    ok: true,
    payload,
    code: payload.code ?? null,
    warnUnlimitedHundred: isUnlimitedHundredPercent(type, b.amount, b.usage_limit),
  }
}

export function parseDiscountId(v: unknown): string | null {
  return typeof v === 'string' && DISCOUNT_ID_RE.test(v) ? v : null
}

export function parseLogCode(v: unknown): string | null {
  if (typeof v !== 'string') return null
  const t = v.trim().toUpperCase()
  return t && t.length <= 16 ? t : null
}
