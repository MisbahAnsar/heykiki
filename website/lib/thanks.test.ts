import test from 'node:test'
import assert from 'node:assert/strict'
import { isTrialCheckout, thanksOutcome } from './thanks.ts'

test('succeeded, active and trialing are success', () => {
  assert.equal(thanksOutcome('succeeded'), 'success')
  assert.equal(thanksOutcome('active'), 'success')
  assert.equal(thanksOutcome('trialing'), 'success')
  assert.equal(thanksOutcome('ACTIVE'), 'success')
  assert.equal(thanksOutcome(''), 'success')
})

test('pending is not failure', () => {
  assert.equal(thanksOutcome('pending'), 'pending')
  assert.equal(thanksOutcome('PENDING'), 'pending')
})

test('only clear failures show the failure text', () => {
  assert.equal(thanksOutcome('failed'), 'failure')
  assert.equal(thanksOutcome('cancelled'), 'failure')
  assert.equal(thanksOutcome('canceled'), 'failure')
  assert.equal(thanksOutcome('expired'), 'failure')
})

test('unknown statuses are not treated as failure', () => {
  assert.equal(thanksOutcome('processing'), 'pending')
  assert.equal(thanksOutcome('wat'), 'pending')
})

test('trial checkout copy applies to success and trialing', () => {
  assert.equal(isTrialCheckout('trialing'), true)
  assert.equal(isTrialCheckout('succeeded'), true)
  assert.equal(isTrialCheckout('active'), true)
  assert.equal(isTrialCheckout('pending'), false)
  assert.equal(isTrialCheckout('failed'), false)
})
