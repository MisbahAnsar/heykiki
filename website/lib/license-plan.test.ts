import test from 'node:test'
import assert from 'node:assert/strict'
import { inTrial, lookupPlan, planFromRecords } from './license-plan.ts'
import { PRODUCT_IDS } from './plan.ts'

const now = new Date('2026-12-13T10:00:00Z')

test('the subscription product decides Basic or Pro', () => {
  const sub = (product_id: string) => ({ product_id, created_at: '2026-12-12T00:00:00Z', trial_period_days: 0 })
  assert.equal(planFromRecords({}, sub(PRODUCT_IDS.basicMonthly), now)?.plan, 'basic')
  assert.equal(planFromRecords({}, sub(PRODUCT_IDS.basicYearly), now)?.plan, 'basic')
  assert.equal(planFromRecords({}, sub(PRODUCT_IDS.proMonthly), now)?.plan, 'pro')
  // A key bought as the old $9.99 Pro, before that product became Basic monthly.
  assert.equal(planFromRecords({ created_at: '2026-11-01T00:00:00Z' }, sub(PRODUCT_IDS.basicMonthly), now)?.plan, 'pro')
  assert.equal(planFromRecords({}, sub('pdt_something_else'), now), null)
})

test('the 7-day Pro trial is detected, and ends', () => {
  const trial = { product_id: PRODUCT_IDS.proMonthly, created_at: '2026-12-10T00:00:00Z', trial_period_days: 7 }
  assert.equal(inTrial(trial, now), true)
  assert.equal(planFromRecords({}, trial, now)?.trial, true)
  assert.equal(inTrial(trial, new Date('2026-12-18T00:00:00Z')), false)
  assert.equal(planFromRecords({}, { ...trial, product_id: PRODUCT_IDS.basicMonthly }, now)?.trial, false)
})

test('looks up instance, key and subscription; needs the API key', async () => {
  const paths: string[] = []
  const fetchMock = (async (url: string) => {
    const path = new URL(url).pathname
    paths.push(path)
    const bodies: Record<string, unknown> = {
      '/license_key_instances/lki_1': { license_key_id: 'lk_1' },
      '/license_keys/lk_1': { key: 'made-up-key', subscription_id: 'sub_1', product_id: PRODUCT_IDS.basicYearly },
      '/subscriptions/sub_1': { product_id: PRODUCT_IDS.basicYearly, created_at: '2026-12-12T00:00:00Z', trial_period_days: 0 },
    }
    return Response.json(bodies[path] ?? {}, { status: bodies[path] ? 200 : 404 })
  }) as typeof fetch
  const deps = { apiKey: 'dodo_test_x', base: 'http://dodo.test', fetch: fetchMock, now }
  assert.equal((await lookupPlan({ key: 'made-up-key', instanceId: 'lki_1' }, deps))?.plan, 'basic')
  assert.deepEqual(paths, ['/license_key_instances/lki_1', '/license_keys/lk_1', '/subscriptions/sub_1'])
  assert.equal(await lookupPlan({ key: 'someone-elses-key', instanceId: 'lki_1' }, deps), null)
  assert.equal(await lookupPlan({ key: 'made-up-key', instanceId: 'lki_1' }, { ...deps, apiKey: undefined }), null)
})
