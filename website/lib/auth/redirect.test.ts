import test from 'node:test'
import assert from 'node:assert/strict'
import { canonicalOrigin, oauthCallbackUrl, safeNext, publicOrigin } from './redirect.ts'

test('canonical origin: live site always www https, local and previews unchanged', () => {
  assert.equal(canonicalOrigin('https://heykiki.lol'), 'https://www.heykiki.lol')
  assert.equal(canonicalOrigin('https://www.heykiki.lol'), 'https://www.heykiki.lol')
  assert.equal(canonicalOrigin('http://heykiki.lol'), 'https://www.heykiki.lol')
  assert.equal(canonicalOrigin('http://localhost:3000'), 'http://localhost:3000')
  assert.equal(canonicalOrigin('http://127.0.0.1:3000'), 'http://127.0.0.1:3000')
  assert.equal(canonicalOrigin('https://heykiki-abc.vercel.app'), 'https://heykiki-abc.vercel.app')
})

test('oauth callback URL has no query string', () => {
  assert.equal(oauthCallbackUrl('https://www.heykiki.lol'), 'https://www.heykiki.lol/auth/callback')
  assert.equal(oauthCallbackUrl('https://heykiki.lol'), 'https://www.heykiki.lol/auth/callback')
  assert.equal(oauthCallbackUrl('http://localhost:3000'), 'http://localhost:3000/auth/callback')
  assert.ok(!oauthCallbackUrl('https://www.heykiki.lol').includes('?'))
})

test('safeNext only allows same-site paths', () => {
  assert.equal(safeNext(undefined), '/account')
  assert.equal(safeNext('/account'), '/account')
  assert.equal(safeNext('/pricing'), '/pricing')
  assert.equal(safeNext('//evil.example'), '/account')
  assert.equal(safeNext('https://evil.example'), '/account')
  assert.equal(safeNext('/\\evil'), '/account')
})

test('publicOrigin prefers the live host in production', () => {
  const fallback = new URL('http://localhost:3000/auth/callback')
  const live = publicOrigin(new Request('https://www.heykiki.lol/auth/callback', { headers: { 'x-forwarded-host': 'www.heykiki.lol', 'x-forwarded-proto': 'https' } }), fallback, 'production')
  assert.equal(live, 'https://www.heykiki.lol')
  const apex = publicOrigin(new Request('https://heykiki.lol/auth/callback', { headers: { 'x-forwarded-host': 'heykiki.lol' } }), fallback, 'production')
  assert.equal(apex, 'https://www.heykiki.lol')
  const none = publicOrigin(new Request('http://localhost:3000/auth/callback'), fallback, 'production')
  assert.equal(none, 'http://localhost:3000')
  const localDev = publicOrigin(new Request('https://www.heykiki.lol/auth/callback', { headers: { 'x-forwarded-host': 'www.heykiki.lol' } }), fallback, 'development')
  assert.equal(localDev, 'http://localhost:3000')
})
