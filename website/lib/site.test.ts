import test from 'node:test'
import assert from 'node:assert/strict'
import {
  BASIC_CHECKOUT_URL,
  BASIC_YEARLY_CHECKOUT_URL,
  DODO_CATALOG,
  DOWNLOAD_REQUIREMENTS,
  LIVE_DODO_PRODUCT_ID,
  PRO_CHECKOUT_URL,
  PRO_YEARLY_CHECKOUT_URL,
  liveCheckoutUrl,
  resolveCatalogProductId,
  resolveCheckoutUrl,
} from './site.ts'

const LIVE = liveCheckoutUrl(LIVE_DODO_PRODUCT_ID)
const LIVE_URL = 'https://checkout.dodopayments.com/buy/pdt_0NthfeIYMGTVp3hghWQPH?quantity=1'
const TEST_URL = 'https://test.checkout.dodopayments.com/buy/pdt_0NsIwL9xD93J1EAuwUbh5?quantity=1'

function collectWarn() {
  const warnings: string[] = []
  return {
    warnings,
    warn: (message: string) => warnings.push(message),
  }
}

test('full live Dodo checkout URL is used as is', () => {
  const { warnings, warn } = collectWarn()
  assert.equal(resolveCheckoutUrl(LIVE_URL, '', warn), LIVE_URL)
  assert.equal(warnings.length, 0)
})

test('full test Dodo checkout URL is used as is', () => {
  const { warnings, warn } = collectWarn()
  assert.equal(resolveCheckoutUrl(TEST_URL, '', warn), TEST_URL)
  assert.equal(warnings.length, 0)
})

test('bare product id becomes the live buy link', () => {
  const { warnings, warn } = collectWarn()
  assert.equal(
    resolveCheckoutUrl(LIVE_DODO_PRODUCT_ID, '', warn),
    LIVE_URL,
  )
  assert.equal(
    resolveCheckoutUrl('pdt_0Ns1MTt5XGrsmK02e81s3', '', warn),
    'https://checkout.dodopayments.com/buy/pdt_0Ns1MTt5XGrsmK02e81s3?quantity=1',
  )
  assert.equal(
    resolveCheckoutUrl('', 'pdt_abc123', warn),
    'https://checkout.dodopayments.com/buy/pdt_abc123?quantity=1',
  )
  assert.equal(warnings.length, 0)
})

test('empty values fall back to the live product link', () => {
  const { warnings, warn } = collectWarn()
  assert.equal(resolveCheckoutUrl('', '', warn), LIVE)
  assert.equal(resolveCheckoutUrl(undefined, undefined, warn), LIVE)
  assert.equal(warnings.length, 0)
})

test('junk relative paths fall back and warn once', () => {
  for (const junk of ['/pdt_x', 'foo']) {
    const { warnings, warn } = collectWarn()
    assert.equal(resolveCheckoutUrl(junk, '', warn), LIVE)
    assert.equal(warnings.length, 1)
  }
})

test('download requirements name Apple silicon and macOS 14, not Intel', () => {
  assert.match(DOWNLOAD_REQUIREMENTS, /Apple silicon Mac \(M1 or later\)/)
  assert.match(DOWNLOAD_REQUIREMENTS, /macOS 14/)
  assert.doesNotMatch(DOWNLOAD_REQUIREMENTS, /Intel/)
})

test('non-Dodo host falls back and warns', () => {
  const { warnings, warn } = collectWarn()
  assert.equal(resolveCheckoutUrl('https://evil.com/buy/pdt_x', '', warn), LIVE)
  assert.equal(warnings.length, 1)
})

test('pricing checkout URLs match the live Dodo catalog', () => {
  assert.equal(BASIC_CHECKOUT_URL, liveCheckoutUrl(DODO_CATALOG.basicMonthly))
  assert.equal(BASIC_YEARLY_CHECKOUT_URL, liveCheckoutUrl(DODO_CATALOG.basicYearly))
  assert.equal(PRO_CHECKOUT_URL, liveCheckoutUrl(DODO_CATALOG.proMonthly))
  assert.equal(PRO_YEARLY_CHECKOUT_URL, liveCheckoutUrl(DODO_CATALOG.proYearly))
  assert.notEqual(PRO_CHECKOUT_URL, BASIC_CHECKOUT_URL)
  assert.equal(LIVE_DODO_PRODUCT_ID, DODO_CATALOG.proMonthly)
})

test('stale Pro env that still holds Basic monthly is ignored', () => {
  assert.equal(
    resolveCatalogProductId(
      ['pdt_0Ns1MTt5XGrsmK02e81s3', 'https://checkout.dodopayments.com/buy/pdt_0Ns1MTt5XGrsmK02e81s3?quantity=1'],
      DODO_CATALOG.proMonthly,
      [DODO_CATALOG.basicMonthly, DODO_CATALOG.basicYearly],
    ),
    DODO_CATALOG.proMonthly,
  )
  assert.equal(
    resolveCatalogProductId(
      [undefined, DODO_CATALOG.proMonthly],
      DODO_CATALOG.proYearly,
      [DODO_CATALOG.basicMonthly],
    ),
    DODO_CATALOG.proMonthly,
  )
})
