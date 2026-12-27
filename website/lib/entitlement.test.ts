import test from 'node:test'
import assert from 'node:assert/strict'
import { makeEntitlement, OUTAGE_GRACE_DAYS, REFUSED_KEYS_PER_MINUTE, type EntitlementDeps } from './entitlement.ts'
import type { DodoResult } from './dodo.ts'
import type { PlanLookup } from './license-plan.ts'
import { memoryUsageStore, type UsageStore } from './usage/store.ts'

const KEY = 'MADE-UP-KEY-FOR-TESTS-0001'
const INSTANCE = 'lki_made_up_instance'
const DAY = 86_400_000

/** Dodo as the test wants it: a status per key, or null for "unreachable". */
function world(opts: { lookup?: PlanLookup | null } = {}) {
  let t = new Date('2026-12-14T10:00:00Z').getTime()
  const store: UsageStore = memoryUsageStore(() => t)
  const answers = new Map<string, DodoResult | null>()
  let dodoDown: DodoResult | null | 'up' = 'up'
  let calls = 0
  let ip = '198.51.100.1'
  const deps: EntitlementDeps = {
    validate: async (key) => {
      calls += 1
      if (dodoDown !== 'up') return dodoDown
      return answers.get(key) ?? { status: 404, body: { message: 'not found' } }
    },
    lookup: async () => (opts.lookup === undefined ? { plan: 'pro', trial: false, productId: 'pdt_pro' } : opts.lookup),
    store: async () => store,
    clientIp: () => ip,
    env: {},
    now: () => t,
  }
  return {
    deps,
    store,
    valid: (key = KEY) => answers.set(key, { status: 200, body: { valid: true } }),
    cancelled: (key = KEY) => answers.set(key, { status: 200, body: { valid: false } }),
    down: (r: DodoResult | null = null) => { dodoDown = r },
    up: () => { dodoDown = 'up' },
    advance: (ms: number) => { t += ms },
    from: (address: string) => { ip = address },
    calls: () => calls,
  }
}

const req = (key = KEY, extra: Record<string, string> = {}) =>
  new Request('http://localhost/api/chat', { method: 'POST', headers: { 'x-heykiki-license': key, 'x-heykiki-instance': INSTANCE, ...extra } })

test('a key Dodo confirms gets its plan; the answer is cached for a few minutes', async () => {
  const w = world()
  w.valid()
  const ent = makeEntitlement(w.deps)
  const first = await ent(req())
  assert.deepEqual({ ok: first.ok, plan: first.ok && first.plan }, { ok: true, plan: 'pro' })
  assert.ok(first.ok && first.keyHash && first.instance === INSTANCE)
  await ent(req())
  assert.equal(w.calls(), 1)
})

test('a key Dodo turns down is 402', async () => {
  const w = world()
  const res = await makeEntitlement(w.deps)(req('RANDOM-KEY-12345678'))
  assert.deepEqual(res, { ok: false, status: 402, reason: 'invalid license' })
})

test('Dodo down, rate-limited or garbled: a key never confirmed gets nothing, and never a 403 or 404', async () => {
  for (const outage of [null, { status: 500, body: null }, { status: 429, body: null }, { status: 503, body: null }, { status: 200, body: '<html>' }, { status: 400, body: null }]) {
    const w = world()
    w.down(outage)
    const res = await makeEntitlement(w.deps)(req('RANDOM-KEY-12345678'))
    assert.deepEqual(res, { ok: false, status: 502, reason: 'license check unavailable' }, JSON.stringify(outage))
  }
})

test('a paying user keeps working through an outage on the same server', async () => {
  const w = world({ lookup: { plan: 'basic', trial: false, productId: 'pdt_basic' } })
  w.valid()
  const ent = makeEntitlement(w.deps)
  assert.equal((await ent(req())).ok, true)
  w.down()
  w.advance(10 * 60_000)
  const during = await ent(req())
  assert.ok(during.ok && during.plan === 'basic' && during.keyHash)
})

test('... and on any other server, from the shared record, plan and trial included', async () => {
  const w = world({ lookup: { plan: 'pro', trial: true, productId: 'pdt_pro' } })
  w.valid()
  await makeEntitlement(w.deps)(req())
  w.down({ status: 429, body: null })
  w.advance(DAY)
  const other = await makeEntitlement(w.deps)(req())
  assert.ok(other.ok && other.plan === 'pro' && other.trial === true && other.instance === INSTANCE)
  // A different activation of the same key was never confirmed.
  const elsewhere = await makeEntitlement(w.deps)(new Request('http://localhost/api/chat', { headers: { 'x-heykiki-license': KEY, 'x-heykiki-instance': 'lki_other' } }))
  assert.equal(elsewhere.ok, false)
})

test(`the outage grace ends ${OUTAGE_GRACE_DAYS} days after Dodo last confirmed the key`, async () => {
  const w = world()
  w.valid()
  const ent = makeEntitlement(w.deps)
  await ent(req())
  w.down()
  w.advance(OUTAGE_GRACE_DAYS * DAY + 60_000)
  assert.deepEqual(await ent(req()), { ok: false, status: 502, reason: 'license check unavailable' })
  assert.deepEqual(await makeEntitlement(w.deps)(req()), { ok: false, status: 502, reason: 'license check unavailable' })
})

test('a cancelled key loses the outage grace everywhere as soon as Dodo says so', async () => {
  const w = world()
  w.valid()
  await makeEntitlement(w.deps)(req())
  w.advance(10 * 60_000)
  w.cancelled()
  const ent = makeEntitlement(w.deps)
  assert.equal((await ent(req())).ok, false)
  w.down()
  w.advance(2 * 60_000)
  assert.equal((await ent(req())).ok, false)
  assert.equal((await makeEntitlement(w.deps)(req())).ok, false)
})

test('the app\'s Basic header lowers an unknown plan, never raises one', async () => {
  const w = world({ lookup: null })
  w.valid()
  const basic = await makeEntitlement(w.deps)(req(KEY, { 'x-heykiki-plan': 'basic' }))
  assert.ok(basic.ok && basic.plan === 'basic')
  const w2 = world({ lookup: { plan: 'basic', trial: false, productId: 'pdt_basic' } })
  w2.valid()
  const claimed = await makeEntitlement(w2.deps)(req(KEY, { 'x-heykiki-plan': 'pro' }))
  assert.ok(claimed.ok && claimed.plan === 'basic')
})

test('an address guessing keys is slowed down before Dodo is asked again', async () => {
  const w = world()
  const ent = makeEntitlement(w.deps)
  for (let i = 0; i < REFUSED_KEYS_PER_MINUTE; i++) assert.equal((await ent(req(`GUESS-KEY-${i}-123456`))).ok, false)
  const calls = w.calls()
  assert.deepEqual(await ent(req('GUESS-KEY-next-123456')), { ok: false, status: 429, reason: 'slow down' })
  assert.equal(w.calls(), calls)
  w.valid()
  w.from('198.51.100.2')
  assert.equal((await ent(req())).ok, true)
  w.from('198.51.100.1')
  w.advance(61_000)
  assert.equal((await ent(req('GUESS-KEY-later-123456'))).ok, false)
  assert.equal(w.calls(), calls + 2)
})

test('no key is a free user (voice preview only); ALLOW_UNLICENSED_VOICE=0 refuses it', async () => {
  const w = world()
  const none = new Request('http://localhost/api/speak', { method: 'POST' })
  assert.deepEqual(await makeEntitlement(w.deps)(none), { ok: true, plan: 'none' })
  assert.deepEqual(await makeEntitlement({ ...w.deps, env: { ALLOW_UNLICENSED_VOICE: '0' } })(none), { ok: false, status: 402, reason: 'pro required' })
  assert.equal(w.calls(), 0)
})

test('without a shared store the outage rule still holds on this server', async () => {
  const w = world()
  w.valid()
  const ent = makeEntitlement({ ...w.deps, store: async () => null })
  assert.equal((await ent(req())).ok, true)
  w.down()
  w.advance(6 * 60_000)
  assert.equal((await ent(req())).ok, true)
  assert.equal((await makeEntitlement({ ...w.deps, store: async () => null })(req())).ok, false)
})

test('lookup rejection propagates when validate succeeds and is ignored when validate fails', async () => {
  const w = world()
  w.valid()
  const boom = new Error('lookup store down')
  const entOk = makeEntitlement({ ...w.deps, lookup: async () => { throw boom } })
  await assert.rejects(() => entOk(req()), /lookup store down/)

  w.cancelled('BAD-KEY-1234567890')
  const entBad = makeEntitlement({ ...w.deps, lookup: async () => { throw boom } })
  const res = await entBad(req('BAD-KEY-1234567890'))
  assert.equal(res.ok, false)
})
