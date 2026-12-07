// Site-wide constants. HeyKiki Pro checkout is live on Dodo Payments.

/** The notarized Apple-silicon .dmg in public/downloads (not the App Store). */
export const DOWNLOAD_URL = '/downloads/HeyKiki.dmg'

/** Shown next to download buttons. Do not gate Intel via user agent; Safari reports "Intel Mac OS X" on all Macs. */
export const DOWNLOAD_REQUIREMENTS =
  'Requires an Apple silicon Mac (M1 or later) and macOS 14+'

/** Live Dodo product for HeyKiki Pro. Override with NEXT_PUBLIC_DODO_PRODUCT_ID if needed. */
export const LIVE_DODO_PRODUCT_ID = 'pdt_0Ns1MTt5XGrsmK02e81s3'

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

/** Dodo Payments checkout for HeyKiki Pro (live). License key is emailed after checkout. */
export const PRO_CHECKOUT_URL = resolveCheckoutUrl(
  process.env.NEXT_PUBLIC_PRO_CHECKOUT_URL,
  process.env.NEXT_PUBLIC_DODO_PRODUCT_ID,
)

/** USD a month. Keep in sync with the Dodo product price. */
export const PRO_PRICE = '9.99'
/** Support, cancellation and refund requests. Temporary personal address: change before launch. */
export const CONTACT_EMAIL = 'misbaansari444@gmail.com'
