import test from 'node:test'
import assert from 'node:assert/strict'
import { adminGate } from './auth.ts'
import { formatDiscountAmount, isUnlimitedHundredPercent, percentageToBasisPoints } from './amount.ts'
import { dodoErrorMessage, INVALID_KEY_MESSAGE, scrubSecrets } from './errors.ts'
import { parseCreateBody, parseDiscountId } from './validate.ts'

const allow = ['owner@example.com']
const owner = { email: 'Owner@Example.com', email_confirmed_at: '2026-01-01' }

test('admin gate: signed out is a 404', () => {
  assert.deepEqual(adminGate(null, allow), { ok: false })
  assert.deepEqual(adminGate(undefined, allow), { ok: false })
  assert.deepEqual(adminGate({ email: null, email_confirmed_at: 'x' }, allow), { ok: false })
})

test('admin gate: wrong e-mail is a 404', () => {
  assert.deepEqual(adminGate({ email: 'other@example.com', email_confirmed_at: 'x' }, allow), { ok: false })
  assert.deepEqual(adminGate({ email: 'owner@example.com.evil.io', email_confirmed_at: 'x' }, allow), { ok: false })
  assert.deepEqual(adminGate({ email: 'xowner@example.com', email_confirmed_at: 'x' }, allow), { ok: false })
  assert.deepEqual(adminGate(owner, []), { ok: false })
  assert.deepEqual(adminGate({ email: 'owner@example.com' }, allow), { ok: false })
})

test('admin gate: right e-mail is allowed', () => {
  assert.deepEqual(adminGate(owner, allow), { ok: true, email: 'owner@example.com' })
  assert.deepEqual(adminGate({ email: 'owner@example.com', confirmed_at: 'x' }, allow), { ok: true, email: 'owner@example.com' })
})

test('percentage to basis points (100 → 10000)', () => {
  assert.equal(percentageToBasisPoints(100), 10_000)
  assert.equal(percentageToBasisPoints('100'), 10_000)
  assert.equal(percentageToBasisPoints(15), 1500)
  assert.equal(percentageToBasisPoints(5.4), 540)
  assert.equal(percentageToBasisPoints(1), 100)
  assert.equal(percentageToBasisPoints(0), null)
  assert.equal(percentageToBasisPoints(-1), null)
  assert.equal(percentageToBasisPoints(101), null)
  assert.equal(percentageToBasisPoints(''), null)
  assert.equal(percentageToBasisPoints(null), null)
  assert.equal(percentageToBasisPoints('nope'), null)
})

test('100% with no usage limit is warned', () => {
  assert.equal(isUnlimitedHundredPercent('percentage', 100, ''), true)
  assert.equal(isUnlimitedHundredPercent('percentage', 100, null), true)
  assert.equal(isUnlimitedHundredPercent('percentage', 100, 1), false)
  assert.equal(isUnlimitedHundredPercent('percentage', 50, ''), false)
  assert.equal(isUnlimitedHundredPercent('flat', 100, ''), false)
})

test('create body: percentage 100% becomes 10000 basis points', () => {
  const r = parseCreateBody({
    name: 'tester',
    type: 'percentage',
    amount: 100,
    usage_limit: 1,
    per_customer_usage_limit: 1,
    restricted_to: 'pdt_abc123',
  }, 'pdt_fallback')
  assert.equal(r.ok, true)
  if (!r.ok) return
  assert.equal(r.payload.type, 'percentage')
  assert.equal(r.payload.amount, 10_000)
  assert.equal(r.payload.usage_limit, 1)
  assert.equal(r.payload.restricted_to?.[0], 'pdt_abc123')
  assert.equal(r.warnUnlimitedHundred, false)
})

test('create body: blank code is omitted so Dodo can generate one', () => {
  const r = parseCreateBody({ name: 'auto', type: 'percentage', amount: 10, code: '  ' }, 'pdt_abc123')
  assert.equal(r.ok, true)
  if (!r.ok) return
  assert.equal('code' in r.payload, false)
  assert.equal(r.code, null)
})

test('create body: flat amount uses cents and a default USD currency option', () => {
  const r = parseCreateBody({ name: 'five', type: 'flat', amount: 5, restricted_to: '' }, 'pdt_abc123')
  assert.equal(r.ok, true)
  if (!r.ok) return
  assert.equal(r.payload.amount, 500)
  assert.deepEqual(r.payload.currency_options, [{
    currency: 'USD',
    is_default: true,
    max_amount_possible: 500,
    minimum_subtotal: 0,
  }])
  assert.equal(r.payload.restricted_to?.[0], 'pdt_abc123')
})

test('create body: rejects a short code and a per-customer limit above the usage limit', () => {
  assert.equal(parseCreateBody({ name: 'x', type: 'percentage', amount: 10, code: 'AB' }, 'pdt_abc123').ok, false)
  assert.equal(parseCreateBody({
    name: 'x', type: 'percentage', amount: 10, usage_limit: 1, per_customer_usage_limit: 2,
  }, 'pdt_abc123').ok, false)
})

const catalog = ['pdt_basicM', 'pdt_basicY', 'pdt_proM', 'pdt_proY']

test('create body: several catalog plans are kept in restricted_to', () => {
  const r = parseCreateBody({
    name: 'spring',
    type: 'percentage',
    amount: 20,
    restricted_to: ['pdt_basicM', 'pdt_proY'],
  }, 'pdt_proM', catalog)
  assert.equal(r.ok, true)
  if (!r.ok) return
  assert.deepEqual(r.payload.restricted_to, ['pdt_basicM', 'pdt_proY'])
})

test('create body: allowed list rejects a product that is not a catalog plan', () => {
  const r = parseCreateBody({
    name: 'nope',
    type: 'percentage',
    amount: 10,
    restricted_to: 'pdt_stranger',
  }, 'pdt_proM', catalog)
  assert.equal(r.ok, false)
  if (r.ok) return
  assert.match(r.error, /unknown plan product/)
})

test('create body: empty restrict-to falls back to the default catalog plan', () => {
  const r = parseCreateBody({ name: 'auto', type: 'percentage', amount: 10, restricted_to: [] }, 'pdt_proM', catalog)
  assert.equal(r.ok, true)
  if (!r.ok) return
  assert.deepEqual(r.payload.restricted_to, ['pdt_proM'])
})

test('Dodo 401/403 is a fixed permission sentence; other errors stay plain; keys are scrubbed', () => {
  assert.equal(dodoErrorMessage(401, { message: 'nope' }), INVALID_KEY_MESSAGE)
  assert.equal(dodoErrorMessage(403, { message: 'nope' }), INVALID_KEY_MESSAGE)
  assert.equal(dodoErrorMessage(422, { message: 'code already exists' }), 'code already exists')
  assert.equal(scrubSecrets('used dodo_test_AbCd1234.secret'), 'used [redacted]')
  assert.equal(scrubSecrets('Authorization: Bearer abc.def'), 'Authorization: [redacted]')
  assert.equal(formatDiscountAmount({ type: 'percentage', amount: 10_000 }), '100%')
  assert.equal(parseDiscountId('dsc_qxxEmg5PuM1uNTE0LgkP9'), 'dsc_qxxEmg5PuM1uNTE0LgkP9')
  assert.equal(parseDiscountId('../etc/passwd'), null)
})
