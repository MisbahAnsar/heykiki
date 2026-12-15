import test from 'node:test'
import assert from 'node:assert/strict'
import { DODO_CATALOG, liveCheckoutUrl } from './site.ts'
import {
  CHAT_PER_DAY_BASIC,
  CHAT_PER_DAY_PRO,
  CHAT_PER_MONTH_BASIC,
  CHAT_PER_MONTH_PRO,
  DISCOUNT_PLAN_OPTIONS,
  PRODUCT_IDS,
  chatPerDay,
  discountAllowedProductIds,
  dodoPlanFields,
  labelDiscountProducts,
  planCheckoutUrl,
  resolvePlan,
  resolvePlanFromDodo,
} from './plan.ts'

test('chat caps are 80 basic / 250 pro a day, 1,500 / 3,000 a month', () => {
  assert.equal(CHAT_PER_DAY_BASIC, 80)
  assert.equal(CHAT_PER_DAY_PRO, 250)
  assert.deepEqual([CHAT_PER_MONTH_BASIC, CHAT_PER_MONTH_PRO], [1_500, 3_000])
  assert.equal(chatPerDay('basic'), 80)
  assert.equal(chatPerDay('pro'), 250)
  assert.equal(chatPerDay('none'), 0)
})

test('product id fallbacks match the live Dodo catalog', () => {
  assert.equal(PRODUCT_IDS.basicMonthly, 'pdt_0Ns1MTt5XGrsmK02e81s3')
  assert.equal(PRODUCT_IDS.basicYearly, 'pdt_0Nthf27v3iIZqCRtOWf8F')
  assert.equal(PRODUCT_IDS.proMonthly, 'pdt_0NthfeIYMGTVp3hghWQPH')
  assert.equal(PRODUCT_IDS.proYearly, 'pdt_0Nthfy6Cny4S9YY1TIStk')
  assert.equal(PRODUCT_IDS.legacyPro, PRODUCT_IDS.basicMonthly)
  assert.notEqual(PRODUCT_IDS.proMonthly, PRODUCT_IDS.basicMonthly)
  assert.equal(PRODUCT_IDS.basicMonthly, DODO_CATALOG.basicMonthly)
  assert.equal(PRODUCT_IDS.proMonthly, DODO_CATALOG.proMonthly)
})

test('discount plan options cover all four live products', () => {
  assert.deepEqual(
    DISCOUNT_PLAN_OPTIONS.map((p) => p.key),
    ['basicMonthly', 'basicYearly', 'proMonthly', 'proYearly'],
  )
  assert.deepEqual(discountAllowedProductIds().sort(), [
    PRODUCT_IDS.basicMonthly,
    PRODUCT_IDS.basicYearly,
    PRODUCT_IDS.proMonthly,
    PRODUCT_IDS.proYearly,
  ].sort())
  assert.equal(labelDiscountProducts([PRODUCT_IDS.proMonthly, PRODUCT_IDS.basicYearly]), 'Pro monthly, Basic yearly')
  assert.equal(labelDiscountProducts([]), 'all')
})

test('checkout URLs go through liveCheckoutUrl', () => {
  assert.equal(planCheckoutUrl(PRODUCT_IDS.proMonthly), liveCheckoutUrl(PRODUCT_IDS.proMonthly))
  assert.equal(
    planCheckoutUrl(PRODUCT_IDS.basicMonthly),
    'https://checkout.dodopayments.com/buy/pdt_0Ns1MTt5XGrsmK02e81s3?quantity=1',
  )
})

test('missing plan field grandfathers to Pro', () => {
  assert.equal(resolvePlan({}), 'pro')
  assert.equal(resolvePlan({ productId: null, metadataPlan: null, entitlement: null }), 'pro')
  assert.equal(resolvePlan({ productId: '', metadataPlan: '  ', entitlement: '' }), 'pro')
  assert.equal(resolvePlanFromDodo({ valid: true }).plan, 'pro')
  assert.equal(resolvePlanFromDodo({}).plan, 'pro')
})

test('product ids resolve to Basic or Pro', () => {
  assert.equal(resolvePlan({ productId: PRODUCT_IDS.basicMonthly }), 'basic')
  assert.equal(resolvePlan({ productId: PRODUCT_IDS.basicYearly }), 'basic')
  assert.equal(resolvePlan({ productId: PRODUCT_IDS.proMonthly }), 'pro')
  assert.equal(resolvePlan({ productId: PRODUCT_IDS.proYearly }), 'pro')
  assert.equal(resolvePlan({ productId: PRODUCT_IDS.legacyPro }), 'basic')
})

test('old $9.99 product stays Pro when entitlement contains Pro', () => {
  assert.equal(
    resolvePlan({ productId: PRODUCT_IDS.legacyPro, entitlement: 'HeyKiki Pro' }),
    'pro',
  )
  assert.equal(
    resolvePlan({ productId: PRODUCT_IDS.legacyPro, entitlement: 'Pro license' }),
    'pro',
  )
  assert.equal(
    resolvePlan({ productId: PRODUCT_IDS.legacyPro, entitlement: 'Pro' }),
    'pro',
  )
})

test('existing Pro on a Basic product id stays Pro', () => {
  assert.equal(resolvePlan({ productId: PRODUCT_IDS.basicMonthly, existing: 'pro' }), 'pro')
  assert.equal(resolvePlan({ productId: PRODUCT_IDS.basicYearly, existing: 'pro' }), 'pro')
  assert.equal(resolvePlan({ productId: 'unknown', existing: 'basic' }), 'basic')
})

test('metadata.plan wins, but Pro entitlement beats metadata basic', () => {
  assert.equal(resolvePlan({ metadataPlan: 'pro', productId: PRODUCT_IDS.basicMonthly }), 'pro')
  assert.equal(resolvePlan({ metadataPlan: 'PRO' }), 'pro')
  assert.equal(resolvePlan({ metadataPlan: 'basic' }), 'basic')
  assert.equal(resolvePlan({ metadataPlan: 'basic', entitlement: 'HeyKiki Pro' }), 'pro')
})

test('entitlement names: Pro stays Pro, Basic is Basic', () => {
  assert.equal(resolvePlan({ entitlement: 'HeyKiki Pro License' }), 'pro')
  assert.equal(resolvePlan({ entitlement: 'basic license' }), 'basic')
  assert.equal(resolvePlan({ entitlement: 'HeyKiki Basic' }), 'basic')
})

test('dodo body: product.id / product.product_id / metadata.plan / entitlements', () => {
  assert.deepEqual(
    dodoPlanFields({
      product: { product_id: PRODUCT_IDS.proMonthly, name: 'HeyKiki Pro' },
      metadata: { plan: 'pro' },
    }),
    {
      productId: PRODUCT_IDS.proMonthly,
      metadataPlan: 'pro',
      entitlement: 'HeyKiki Pro',
    },
  )
  assert.equal(
    resolvePlanFromDodo({ product: { id: PRODUCT_IDS.basicMonthly, name: 'HeyKiki Basic' } }).plan,
    'basic',
  )
  assert.equal(
    resolvePlanFromDodo({
      product: { product_id: PRODUCT_IDS.basicMonthly, name: 'HeyKiki Basic' },
      entitlements: [{ name: 'Pro license' }],
    }).plan,
    'pro',
  )
  assert.equal(resolvePlanFromDodo({ valid: true, product: { name: 'Something unknown' } }).plan, 'pro')
})
