// Site-wide constants. Placeholders until launch — payments are still in test mode.

/** The .dmg in public/downloads (not the App Store). Apple silicon, NOT notarized yet, so macOS asks the user to
 * allow it once (see the FAQ). Replace the file with a notarized build before a real launch (RELEASING.md). */
export const DOWNLOAD_URL = '/downloads/HeyKiki.dmg'

/** Dodo Payments checkout for HeyKiki Pro (licence key emailed after purchase). TEST MODE link: replace with the live link
 * (NEXT_PUBLIC_PRO_CHECKOUT_URL in Vercel) when going live. */
export const PRO_CHECKOUT_URL =
  process.env.NEXT_PUBLIC_PRO_CHECKOUT_URL || 'https://test.checkout.dodopayments.com/buy/pdt_0NsIwL9xD93J1EAuwUbh5?quantity=1'

/** USD a month. Keep in sync with the Dodo product price. */
export const PRO_PRICE = '9.99'
/** Support, cancellation and refund requests. Temporary personal address: change before launch. */
export const CONTACT_EMAIL = 'misbaansari444@gmail.com'
