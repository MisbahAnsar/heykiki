import assert from 'node:assert/strict'
import test from 'node:test'
import { buyerFromSubscription, countBuyers } from './customers.ts'
import { PRODUCT_IDS } from './plan.ts'

const now = new Date('2026-12-13T12:00:00Z')

function sub(over: Record<string, unknown>) {
  return {
    subscription_id: 'sub_1',
    status: 'active',
    created_at: '2026-12-12T00:00:00Z',
    product_id: PRODUCT_IDS.proMonthly,
    product_name: 'HeyKiki Pro',
    trial_period_days: 0,
    customer: { email: 'Sam@Example.com', name: 'Sam' },
    ...over,
  }
}

test('a Pro subscription keeps the checkout email and plan', () => {
  const buyer = buyerFromSubscription(sub({}), now)
  assert.equal(buyer?.email, 'sam@example.com')
  assert.equal(buyer?.name, 'Sam')
  assert.equal(buyer?.plan, 'pro')
  assert.equal(buyer?.product, 'Pro monthly')
  assert.equal(buyer?.trial, false)
})

test('Basic yearly is Basic', () => {
  assert.equal(buyerFromSubscription(sub({ product_id: PRODUCT_IDS.basicYearly }), now)?.plan, 'basic')
})

test('the old Pro product bought before the split stays Pro', () => {
  const buyer = buyerFromSubscription(sub({
    product_id: PRODUCT_IDS.legacyPro,
    created_at: '2026-11-01T00:00:00Z',
  }), now)
  assert.equal(buyer?.plan, 'pro')
})

test('that same product bought after the split is Basic', () => {
  assert.equal(buyerFromSubscription(sub({
    product_id: PRODUCT_IDS.basicMonthly,
    created_at: '2026-12-12T00:00:00Z',
  }), now)?.plan, 'basic')
})

test('a Pro trial is marked while the trial days are still running', () => {
  const buyer = buyerFromSubscription(sub({ trial_period_days: 7, created_at: '2026-12-10T00:00:00Z' }), now)
  assert.equal(buyer?.plan, 'pro')
  assert.equal(buyer?.trial, true)
})

test('an unknown product is kept, not dropped', () => {
  const buyer = buyerFromSubscription(sub({ product_id: 'pdt_other', product_name: 'Something else' }), now)
  assert.equal(buyer?.plan, 'other')
  assert.equal(buyer?.product, 'Something else')
})

test('counts are active people, and a trial is also Pro', () => {
  const buyers = [
    buyerFromSubscription(sub({ subscription_id: 'a', customer: { email: 'a@x.com' } }), now)!,
    buyerFromSubscription(sub({ subscription_id: 'b', product_id: PRODUCT_IDS.basicMonthly, customer: { email: 'b@x.com' } }), now)!,
    buyerFromSubscription(sub({ subscription_id: 'c', product_id: PRODUCT_IDS.basicMonthly, customer: { email: 'b@x.com' } }), now)!,
    buyerFromSubscription(sub({ subscription_id: 'd', status: 'cancelled', customer: { email: 'c@x.com' } }), now)!,
    buyerFromSubscription(sub({ subscription_id: 'e', trial_period_days: 7, created_at: '2026-12-10T00:00:00Z', customer: { email: 'd@x.com' } }), now)!,
  ]
  assert.deepEqual(countBuyers(buyers), { basic: 1, pro: 2, trial: 1 })
})
