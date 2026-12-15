import { DEFAULT_LIMITS } from './limits.ts'
import { BASIC_PRICE, BASIC_YEARLY_PRICE, PRO_PRICE, PRO_YEARLY_PRICE, liveCheckoutUrl } from './site.ts'

export type PlanTier = 'none' | 'basic' | 'pro'

const FALLBACK_IDS = {
  basicMonthly: 'pdt_0Ns1MTt5XGrsmK02e81s3',
  basicYearly: 'pdt_0Nthf27v3iIZqCRtOWf8F',
  proMonthly: 'pdt_0NthfeIYMGTVp3hghWQPH',
  proYearly: 'pdt_0Nthfy6Cny4S9YY1TIStk',
} as const

function envId(name: string, fallback: string, reject: readonly string[] = []): string {
  const v = (typeof process === 'undefined' ? '' : process.env[name] ?? '').trim()
  if (!v || reject.includes(v)) return fallback
  return v
}

/** Live Dodo product ids. Env overrides when set; otherwise the hardcoded fallbacks. */
export const PRODUCT_IDS = {
  basicMonthly: envId('NEXT_PUBLIC_BASIC_MONTHLY_PRODUCT_ID', FALLBACK_IDS.basicMonthly, [FALLBACK_IDS.proMonthly, FALLBACK_IDS.proYearly]),
  basicYearly: envId('NEXT_PUBLIC_BASIC_YEARLY_PRODUCT_ID', FALLBACK_IDS.basicYearly, [FALLBACK_IDS.proMonthly, FALLBACK_IDS.proYearly]),
  proMonthly: envId('NEXT_PUBLIC_PRO_MONTHLY_PRODUCT_ID', FALLBACK_IDS.proMonthly, [FALLBACK_IDS.basicMonthly, FALLBACK_IDS.basicYearly]),
  proYearly: envId('NEXT_PUBLIC_PRO_YEARLY_PRODUCT_ID', FALLBACK_IDS.proYearly, [FALLBACK_IDS.basicMonthly, FALLBACK_IDS.basicYearly]),
  /** The original $9.99 Pro product. Same id as Basic monthly after the split. */
  legacyPro: FALLBACK_IDS.basicMonthly,
} as const

export type DiscountPlanOption = {
  key: 'basicMonthly' | 'basicYearly' | 'proMonthly' | 'proYearly'
  label: string
  price: string
  productId: string
}

/** Plans a discount code can be restricted to. Ids follow PRODUCT_IDS (env overrides included). */
export const DISCOUNT_PLAN_OPTIONS: DiscountPlanOption[] = [
  { key: 'basicMonthly', label: 'Basic monthly', price: `$${BASIC_PRICE}/mo`, productId: PRODUCT_IDS.basicMonthly },
  { key: 'basicYearly', label: 'Basic yearly', price: `$${BASIC_YEARLY_PRICE}/yr`, productId: PRODUCT_IDS.basicYearly },
  { key: 'proMonthly', label: 'Pro monthly', price: `$${PRO_PRICE}/mo`, productId: PRODUCT_IDS.proMonthly },
  { key: 'proYearly', label: 'Pro yearly', price: `$${PRO_YEARLY_PRICE}/yr`, productId: PRODUCT_IDS.proYearly },
]

export function discountAllowedProductIds(): string[] {
  return [...new Set(DISCOUNT_PLAN_OPTIONS.map((p) => p.productId))]
}

export function labelDiscountProducts(ids: string[] | null | undefined): string {
  if (!ids?.length) return 'all'
  const byId = new Map(DISCOUNT_PLAN_OPTIONS.map((p) => [p.productId, p.label]))
  return ids.map((id) => byId.get(id) ?? id).join(', ')
}

const BASIC_IDS = new Set<string>([
  PRODUCT_IDS.basicMonthly,
  PRODUCT_IDS.basicYearly,
  FALLBACK_IDS.basicMonthly,
  FALLBACK_IDS.basicYearly,
])
const PRO_IDS = new Set<string>([
  PRODUCT_IDS.proMonthly,
  PRODUCT_IDS.proYearly,
  FALLBACK_IDS.proMonthly,
  FALLBACK_IDS.proYearly,
])

// The full limits (screen vision, voice, months, the trial) are in limits.ts.
export const CHAT_PER_DAY_BASIC = DEFAULT_LIMITS.basic.chat.day
export const CHAT_PER_DAY_PRO = DEFAULT_LIMITS.pro.chat.day
export const CHAT_PER_MONTH_BASIC = DEFAULT_LIMITS.basic.chat.month
export const CHAT_PER_MONTH_PRO = DEFAULT_LIMITS.pro.chat.month

export function isPaidPlan(plan: PlanTier): boolean {
  return plan === 'basic' || plan === 'pro'
}

export function chatPerDay(plan: PlanTier): number {
  if (plan === 'pro') return CHAT_PER_DAY_PRO
  if (plan === 'basic') return CHAT_PER_DAY_BASIC
  return 0
}

/** Checkout URL on Dodo's live host (same helper the marketing site uses). */
export function planCheckoutUrl(productId: string): string {
  return liveCheckoutUrl(productId)
}

export function looksLikeProEntitlement(name?: string | null): boolean {
  const n = (name ?? '').toLowerCase()
  return n.includes('pro license') || n.includes('heykiki pro') || /(^|[^a-z])pro([^a-z]|$)/.test(n)
}

export function looksLikeBasicEntitlement(name?: string | null): boolean {
  const n = (name ?? '').toLowerCase()
  return n.includes('basic license') || n.includes('heykiki basic')
}

/**
 * Resolve a tier from Dodo product id, metadata `plan`, entitlement name, and whether
 * this install already had Pro. Matches Sources/NudgeCore/Plan.swift.
 *
 * Keys whose entitlement name contains "Pro" stay Pro. Missing plan / unknown → Pro
 * (grandfather: license.json with no plan field, and the old $9.99 product).
 */
export function resolvePlan(input: {
  productId?: string | null
  metadataPlan?: string | null
  entitlement?: string | null
  existing?: PlanTier | null
} = {}): PlanTier {
  const meta = (input.metadataPlan ?? '').trim().toLowerCase()
  if (meta === 'pro') return 'pro'
  if (meta === 'basic') {
    if (looksLikeProEntitlement(input.entitlement)) return 'pro'
    return 'basic'
  }
  if (looksLikeProEntitlement(input.entitlement)) return 'pro'
  if (looksLikeBasicEntitlement(input.entitlement)) return 'basic'
  const id = (input.productId ?? '').trim()
  if (id && PRO_IDS.has(id)) return 'pro'
  if (id && BASIC_IDS.has(id)) {
    if (input.existing === 'pro') return 'pro'
    return 'basic'
  }
  if (input.existing === 'pro' || input.existing === 'basic') return input.existing
  return 'pro'
}

function asRecord(v: unknown): Record<string, unknown> | null {
  return v !== null && typeof v === 'object' && !Array.isArray(v) ? v as Record<string, unknown> : null
}

function asString(v: unknown): string | null {
  if (typeof v === 'string') {
    const t = v.trim()
    return t || null
  }
  return null
}

function entitlementName(v: unknown): string | null {
  if (typeof v === 'string') return asString(v)
  const o = asRecord(v)
  return asString(o?.name) ?? asString(o?.entitlement) ?? asString(o?.title)
}

/** Pull product id / metadata.plan / entitlement name from a Dodo license body if present. */
export function dodoPlanFields(body: unknown): {
  productId: string | null
  metadataPlan: string | null
  entitlement: string | null
} {
  const o = asRecord(body)
  if (!o) return { productId: null, metadataPlan: null, entitlement: null }

  const product = asRecord(o.product)
  const productId =
    asString(product?.id) ??
    asString(product?.product_id) ??
    asString(o.product_id) ??
    asString(o.productId)

  const metadata = asRecord(o.metadata) ?? asRecord(product?.metadata)
  const metadataPlan = asString(metadata?.plan)

  const names: string[] = []
  const direct = entitlementName(o.entitlement)
  if (direct) names.push(direct)
  if (Array.isArray(o.entitlements)) {
    for (const item of o.entitlements) {
      const n = entitlementName(item)
      if (n) names.push(n)
    }
  }
  const productName = asString(product?.name)
  if (productName) names.push(productName)

  return {
    productId,
    metadataPlan,
    entitlement: names.length ? names.join(' ') : null,
  }
}

/** Default plan is Pro when the key is valid but the body has no plan signal (grandfather). */
export function resolvePlanFromDodo(body: unknown, existing?: PlanTier | null): {
  plan: PlanTier
  productId: string | null
} {
  const fields = dodoPlanFields(body)
  return { plan: resolvePlan({ ...fields, existing }), productId: fields.productId }
}
