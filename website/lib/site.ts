// Site-wide constants. Placeholders until launch — no payment or download is wired yet.

/** Signed & notarized .dmg (not the App Store). TODO: point at the real download when the build is notarized. */
export const DOWNLOAD_URL = '#download'

/** Dodo Payments checkout for HeyKiki Pro (licence key emailed after purchase). TEST MODE link: replace with the live link
 * (NEXT_PUBLIC_PRO_CHECKOUT_URL in Vercel) when going live. */
export const PRO_CHECKOUT_URL =
  process.env.NEXT_PUBLIC_PRO_CHECKOUT_URL || 'https://test.checkout.dodopayments.com/buy/pdt_0NsIwL9xD93J1EAuwUbh5?quantity=1'

/** USD a month. Keep in sync with the Dodo product price. */
export const PRO_PRICE = '9.99'
/** Support, cancellation and refund requests. Temporary personal address: change before launch. */
export const CONTACT_EMAIL = 'misbaansari444@gmail.com'
