// Dodo stores percentage discounts in basis points (1% = 100, 100% = 10000).
// https://docs.dodopayments.com/api-reference/discounts/create-discount
// https://docs.dodopayments.com/features/discount-codes

export const PERCENT_BASIS_POINTS = 100
export const MAX_PERCENT = 100
export const MAX_BASIS_POINTS = 10_000

/** `100` (percent) → `10000` (basis points). Rejects 0, negatives, and anything over 100%. */
export function percentageToBasisPoints(percent: unknown): number | null {
  const n = asFiniteNumber(percent)
  if (n === null || n <= 0 || n > MAX_PERCENT) return null
  const bp = Math.round(n * PERCENT_BASIS_POINTS)
  if (bp < 1 || bp > MAX_BASIS_POINTS) return null
  return bp
}

/** Basis points → percent for display (`10000` → `100`). */
export function basisPointsToPercent(amount: number): number {
  return amount / PERCENT_BASIS_POINTS
}

/** Dollars (major units) → cents. Dodo flat `max_amount_possible` is in the currency's smallest unit. */
export function dollarsToCents(dollars: unknown): number | null {
  const n = asFiniteNumber(dollars)
  if (n === null || n <= 0) return null
  const cents = Math.round(n * 100)
  return cents >= 1 ? cents : null
}

export function asFiniteNumber(v: unknown): number | null {
  if (typeof v === 'number' && Number.isFinite(v)) return v
  if (typeof v === 'string' && v.trim() !== '') {
    const n = Number(v)
    return Number.isFinite(n) ? n : null
  }
  return null
}

export function isUnlimitedHundredPercent(type: string, percent: unknown, usageLimit: unknown): boolean {
  const p = asFiniteNumber(percent)
  if (type !== 'percentage' || p !== 100) return false
  if (usageLimit === null || usageLimit === undefined || usageLimit === '') return true
  const n = asFiniteNumber(usageLimit)
  return n === null || n <= 0
}

export type DiscountAmountShape = {
  type: string
  amount: number
  currency_options?: { currency: string; is_default?: boolean; max_amount_possible?: number | null }[] | null
}

export function formatDiscountAmount(d: DiscountAmountShape): string {
  if (d.type === 'percentage') {
    const p = basisPointsToPercent(d.amount)
    return `${p.toLocaleString('en-US', { maximumFractionDigits: 2 })}%`
  }
  const row = d.currency_options?.find((c) => c.is_default) ?? d.currency_options?.[0]
  const cents = row?.max_amount_possible ?? d.amount
  const currency = row?.currency || 'USD'
  try {
    return new Intl.NumberFormat('en-US', { style: 'currency', currency }).format(cents / 100)
  } catch {
    return `${(cents / 100).toFixed(2)} ${currency}`
  }
}
