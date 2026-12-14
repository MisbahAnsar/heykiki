import test from 'node:test'
import assert from 'node:assert/strict'
import { LICENSE_MAX_BODY_BYTES, licenseRequest } from './license-guard.ts'

const post = (body: string, ip: string) =>
  new Request('http://localhost/api/license/validate', { method: 'POST', headers: { 'content-type': 'application/json', 'x-forwarded-for': ip }, body })

test('licence routes read the body as before: JSON as an object, anything else as null', async () => {
  const ok = await licenseRequest(post('{"license_key":"lk_made_up"}', '198.51.100.1'), 'test-read', 30)
  assert.ok(ok.ok)
  assert.deepEqual(ok.body, { license_key: 'lk_made_up' })
  const garbled = await licenseRequest(post('not json', '198.51.100.1'), 'test-read', 30)
  assert.ok(garbled.ok)
  assert.equal(garbled.body, null)
})

test('too many calls from one address are 429 and an oversized body is 413, never 403 or 404', async () => {
  for (let i = 0; i < 3; i++) assert.ok((await licenseRequest(post('{}', '198.51.100.2'), 'test-limit', 3)).ok)
  const limited = await licenseRequest(post('{}', '198.51.100.2'), 'test-limit', 3)
  assert.ok(!limited.ok)
  assert.equal(limited.response.status, 429)
  assert.ok((await licenseRequest(post('{}', '198.51.100.3'), 'test-limit', 3)).ok)
  const big = await licenseRequest(post(JSON.stringify({ license_key: 'x'.repeat(LICENSE_MAX_BODY_BYTES) }), '198.51.100.4'), 'test-big', 30)
  assert.ok(!big.ok)
  assert.equal(big.response.status, 413)
})
