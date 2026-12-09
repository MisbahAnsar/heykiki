// Site-wide constants. HeyKiki Pro checkout is live on Dodo Payments.

/** The notarized Apple-silicon .dmg in public/downloads (not the App Store). */
export const DOWNLOAD_URL = '/downloads/HeyKiki.dmg'

/** Shown next to download buttons. Do not gate Intel via user agent; Safari reports "Intel Mac OS X" on all Macs. */
export const DOWNLOAD_REQUIREMENTS =
  'Requires an Apple silicon Mac (M1 or later) and macOS 14+'

/** Live Dodo catalog. Keep in sync with `lib/plan.ts` and Sources/NudgeCore/Plan.swift. */
export const DODO_CATALOG = {
  basicMonthly: 'pdt_0Ns1MTt5XGrsmK02e81s3',
  basicYearly: 'pdt_0Nthf27v3iIZqCRtOWf8F',
  proMonthly: 'pdt_0NthfeIYMGTVp3hghWQPH',
  proYearly: 'pdt_0Nthfy6Cny4S9YY1TIStk',
} as const

const BASIC_PRODUCT_IDS = [DODO_CATALOG.basicMonthly, DODO_CATALOG.basicYearly] as const
const PRO_PRODUCT_IDS = [DODO_CATALOG.proMonthly, DODO_CATALOG.proYearly] as const

/** Live Dodo product for HeyKiki Pro monthly. */
export const LIVE_DODO_PRODUCT_ID = DODO_CATALOG.proMonthly

const LIVE_CHECKOUT_HOSTS = new Set([
  'checkout.dodopayments.com',
  'test.checkout.dodopayments.com',
])

export function liveCheckoutUrl(productId: string) {
  return `https://checkout.dodopayments.com/buy/${productId}?quantity=1`
}

export function isBareProductId(value: string) {
  return value.startsWith('pdt_') && !value.includes('/') && !/\s/.test(value)
}

export function isAllowedCheckoutUrl(value: string) {
  try {
    const url = new URL(value)
    return url.protocol === 'https:' && LIVE_CHECKOUT_HOSTS.has(url.hostname)
  } catch {
    return false
  }
}

/** Pull a `pdt_…` id from a bare id or a Dodo `/buy/pdt_…` URL. */
export function productIdFromCheckoutValue(value: string): string | null {
  const v = value.trim()
  if (!v) return null
  if (isBareProductId(v)) return v
  try {
    const url = new URL(v)
    if (!LIVE_CHECKOUT_HOSTS.has(url.hostname)) return null
    const m = url.pathname.match(/^\/buy\/(pdt_[A-Za-z0-9]+)$/)
    return m?.[1] ?? null
  } catch {
    return null
  }
}

/**
 * First usable product id from env values. Skips empty, invalid, and ids in `reject`
 * (so a stale Pro env that still holds the Basic monthly id cannot win).
 */
export function resolveCatalogProductId(
  envValues: Array<string | undefined | null>,
  fallback: string,
  reject: readonly string[] = [],
): string {
  const banned = new Set(reject)
  for (const raw of envValues) {
    const id = productIdFromCheckoutValue(raw ?? '')
    if (id && !banned.has(id)) return id
  }
  return fallback
}

/** Build a public checkout URL. Accepts a full Dodo checkout URL or a bare product id. */
export function resolveCheckoutUrl(
  envUrl?: string | null,
  envProductId?: string | null,
  warn: (message: string) => void = console.warn,
) {
  const url = (envUrl ?? '').trim()
  const productId = (envProductId ?? '').trim()
  const fallback = liveCheckoutUrl(LIVE_DODO_PRODUCT_ID)

  if (url) {
    if (isAllowedCheckoutUrl(url)) return url
    if (isBareProductId(url)) return liveCheckoutUrl(url)
    warn('[heykiki] NEXT_PUBLIC_PRO_CHECKOUT_URL is invalid; using the live Dodo checkout link.')
    return fallback
  }

  if (productId) {
    if (isBareProductId(productId)) return liveCheckoutUrl(productId)
    warn('[heykiki] NEXT_PUBLIC_DODO_PRODUCT_ID is invalid; using the live Dodo checkout link.')
    return fallback
  }

  return fallback
}

/** Dodo Payments checkout for HeyKiki Basic monthly (live). */
export const BASIC_CHECKOUT_URL = liveCheckoutUrl(resolveCatalogProductId(
  [process.env.NEXT_PUBLIC_BASIC_MONTHLY_PRODUCT_ID],
  DODO_CATALOG.basicMonthly,
  PRO_PRODUCT_IDS,
))

/** Dodo Payments checkout for HeyKiki Basic yearly (live). */
export const BASIC_YEARLY_CHECKOUT_URL = liveCheckoutUrl(resolveCatalogProductId(
  [process.env.NEXT_PUBLIC_BASIC_YEARLY_PRODUCT_ID],
  DODO_CATALOG.basicYearly,
  PRO_PRODUCT_IDS,
))

/** Dodo Payments checkout for HeyKiki Pro monthly (live). License key is emailed after checkout. */
export const PRO_CHECKOUT_URL = liveCheckoutUrl(resolveCatalogProductId(
  [
    process.env.NEXT_PUBLIC_PRO_MONTHLY_PRODUCT_ID,
    process.env.NEXT_PUBLIC_PRO_CHECKOUT_URL,
    process.env.NEXT_PUBLIC_DODO_PRODUCT_ID,
  ],
  DODO_CATALOG.proMonthly,
  BASIC_PRODUCT_IDS,
))

/** Dodo Payments checkout for HeyKiki Pro yearly (live). */
export const PRO_YEARLY_CHECKOUT_URL = liveCheckoutUrl(resolveCatalogProductId(
  [process.env.NEXT_PUBLIC_PRO_YEARLY_PRODUCT_ID],
  DODO_CATALOG.proYearly,
  BASIC_PRODUCT_IDS,
))

/** Alias used by pricing. Same as PRO_YEARLY_CHECKOUT_URL. */
export const PRO_YEARLY = PRO_YEARLY_CHECKOUT_URL

/** USD. Keep in sync with the Dodo product prices. */
export const BASIC_PRICE = '9'
export const BASIC_YEARLY_PRICE = '86'
export const PRO_PRICE = '14.99'
export const PRO_YEARLY_PRICE = '144'
/** Support, cancellation and refund requests. Temporary personal address: change before launch. */
export const CONTACT_EMAIL = 'misbaansari444@gmail.com'
