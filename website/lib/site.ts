// Site-wide constants. HeyKiki Pro checkout is live on Dodo Payments.

/** The notarized Apple-silicon .dmg in public/downloads (not the App Store). */
export const DOWNLOAD_URL = '/downloads/HeyKiki.dmg'

/** Shown next to download buttons. Do not gate Intel via user agent; Safari reports "Intel Mac OS X" on all Macs. */
export const DOWNLOAD_REQUIREMENTS =
  'Requires an Apple silicon Mac (M1 or later) and macOS 14+'

/** Live Dodo product for HeyKiki Pro monthly. Override with NEXT_PUBLIC_DODO_PRODUCT_ID if needed. */
export const LIVE_DODO_PRODUCT_ID = 'pdt_0NthfeIYMGTVp3hghWQPH'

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

/** Build the public Pro checkout URL. Accepts a full Dodo checkout URL or a bare product id. */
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
export const BASIC_CHECKOUT_URL = resolveCheckoutUrl(
  null,
  process.env.NEXT_PUBLIC_BASIC_MONTHLY_PRODUCT_ID || 'pdt_0Ns1MTt5XGrsmK02e81s3',
)

/** Dodo Payments checkout for HeyKiki Basic yearly (live). */
export const BASIC_YEARLY_CHECKOUT_URL = resolveCheckoutUrl(
  null,
  process.env.NEXT_PUBLIC_BASIC_YEARLY_PRODUCT_ID || 'pdt_0Nthf27v3iIZqCRtOWf8F',
)

/** Dodo Payments checkout for HeyKiki Pro monthly (live). License key is emailed after checkout. */
export const PRO_CHECKOUT_URL = resolveCheckoutUrl(
  process.env.NEXT_PUBLIC_PRO_CHECKOUT_URL,
  process.env.NEXT_PUBLIC_DODO_PRODUCT_ID || process.env.NEXT_PUBLIC_PRO_MONTHLY_PRODUCT_ID,
)

/** Dodo Payments checkout for HeyKiki Pro yearly (live). */
export const PRO_YEARLY_CHECKOUT_URL = resolveCheckoutUrl(
  null,
  process.env.NEXT_PUBLIC_PRO_YEARLY_PRODUCT_ID || 'pdt_0Nthfy6Cny4S9YY1TIStk',
)

/** Alias used by pricing. Same as PRO_YEARLY_CHECKOUT_URL. */
export const PRO_YEARLY = PRO_YEARLY_CHECKOUT_URL

/** USD. Keep in sync with the Dodo product prices. */
export const BASIC_PRICE = '9'
export const BASIC_YEARLY_PRICE = '86'
export const PRO_PRICE = '14.99'
export const PRO_YEARLY_PRICE = '144'
/** Support, cancellation and refund requests. Temporary personal address: change before launch. */
export const CONTACT_EMAIL = 'misbaansari444@gmail.com'
