import { cleanKey, cleanText, DODO_BASE, dodoPost, type DodoResult } from './dodo.ts'
import { lookupPlan, type PlanLookup } from './license-plan.ts'
import { dodoPlanFields, resolvePlan, type PlanTier } from './plan.ts'
import { clientIp } from './ratelimit.ts'
import { dayKey, ipSubject, nextDay, sha256 } from './usage/meter.ts'
import { usageStore, type UsageStore } from './usage/store.ts'

// Who may use the chat and voice servers.
//  - A request with a licence key (x-heykiki-license + x-heykiki-instance) must validate with Dodo.
//  - A request without one is a free user: the app uses it for Kiki's introduction and the "Hear Kiki" preview, so it
//    stays allowed (see speak-handler.ts for what it may say). Set ALLOW_UNLICENSED_VOICE=0 to refuse it.
//  - When Dodo can't answer (down, rate-limited, a garbled reply), a key gets in only if Dodo confirmed it in the last
//    few days, from this server's memory or the shared record in Supabase. A key we have never confirmed is refused
//    with 502, never 403 or 404: the app deletes its licence on those.

/** How long a confirmed licence keeps working while Dodo can't be reached. */
export const OUTAGE_GRACE_DAYS = 3
const DAY = 86_400_000
const OK_TTL = 5 * 60_000
const BAD_TTL = 60_000
/** Keys Dodo turned down in a minute from one address, before that address has to wait (random-key guessing). */
export const REFUSED_KEYS_PER_MINUTE = 10
const LEDGER_LIMIT = 1e12
const STATES = ['p0', 'p1', 'b0', 'b1', 'u0', 'u1'] as const

type Hit = { ok: boolean; plan: PlanTier | null; trial: boolean; at: number }

// `instance` and `keyHash` are set only when Dodo confirmed the licence (now, or before an outage). Free users have
// neither, so callers must not trust a client-sent instance id for them.
export type Entitlement =
  | { ok: true; plan: PlanTier; instance?: string; keyHash?: string; trial?: boolean }
  | { ok: false; status: number; reason: string }

export type EntitlementDeps = {
  validate: (key: string, instance: string) => Promise<DodoResult | null>
  lookup: (key: string, instance: string) => Promise<PlanLookup | null>
  /** The shared store: the confirmed-licence record and the per-address check limit. Null keeps both in memory. */
  store: () => Promise<UsageStore | null>
  clientIp: (req: Request) => string
  env: Record<string, string | undefined>
  now: () => number
}

/**
 * "Dodo confirmed this key on this Mac today": one counter per UTC day, named by hashes of the key and the activation.
 * The state says which plan (p, b, or u when unknown) and whether it is the trial (1).
 */
function ledgerKeys(instance: string, nowMs: number) {
  const id = sha256(instance).slice(0, 16)
  const days = Array.from({ length: OUTAGE_GRACE_DAYS }, (_, i) => dayKey(new Date(nowMs - i * DAY)))
  return days.flatMap((day) => STATES.map((state) => ({ state, key: `lic-ok:${id}:${state}:${day}` })))
}

const stateOf = (plan: PlanTier | null, trial: boolean) => `${plan === 'pro' ? 'p' : plan === 'basic' ? 'b' : 'u'}${trial ? 1 : 0}`

export function makeEntitlement(deps: EntitlementDeps): (req: Request) => Promise<Entitlement> {
  const cache = new Map<string, Hit>()
  /** When Dodo last said yes, per key and activation (kept longer than the cache, for outages). */
  const confirmed = new Map<string, Hit>()

  const store = () => deps.store().catch(() => null)

  async function remember(keyHash: string, instance: string, hit: Hit) {
    const s = await store()
    if (!s) return
    const now = deps.now()
    const key = `lic-ok:${sha256(instance).slice(0, 16)}:${stateOf(hit.plan, hit.trial)}:${dayKey(new Date(now))}`
    const expiresAt = nextDay(new Date(now)).getTime() + OUTAGE_GRACE_DAYS * DAY
    await s.consume(keyHash, [{ key, amount: 1, limit: LEDGER_LIMIT, expiresAt }]).catch(() => {})
  }

  async function forget(keyHash: string, instance: string) {
    const s = await store()
    if (!s) return
    const counters = ledgerKeys(instance, deps.now()).map(({ key }) => ({ key, amount: LEDGER_LIMIT, limit: LEDGER_LIMIT, expiresAt: 0 }))
    await s.refund(keyHash, counters).catch(() => {})
  }

  async function recall(keyHash: string, instance: string): Promise<Hit | null> {
    const s = await store()
    if (!s) return null
    const keys = ledgerKeys(instance, deps.now())
    const used = await s.read(keyHash, keys.map((k) => k.key)).catch(() => null)
    const i = used?.findIndex((n) => n > 0) ?? -1
    if (i < 0) return null
    const state = keys[i].state
    return { ok: true, plan: state[0] === 'p' ? 'pro' : state[0] === 'b' ? 'basic' : null, trial: state[1] === '1', at: deps.now() }
  }

  const refusedKey = () => `dodo-refused:${Math.floor(deps.now() / 60_000)}`

  /** Has this address had too many keys turned down this minute? Then Dodo isn't asked again until it passes. */
  async function guessing(ip: string): Promise<boolean> {
    const s = await store()
    if (!s) return false
    const [refused] = await s.read(ip, [refusedKey()]).catch(() => [0])
    return (refused ?? 0) >= REFUSED_KEYS_PER_MINUTE
  }

  async function countRefusal(ip: string) {
    const s = await store()
    if (!s) return
    const minute = Math.floor(deps.now() / 60_000)
    await s.consume(ip, [{ key: refusedKey(), amount: 1, limit: LEDGER_LIMIT, expiresAt: (minute + 2) * 60_000 }]).catch(() => {})
  }

  return async function entitlementFor(req: Request): Promise<Entitlement> {
    const rawKey = req.headers.get('x-heykiki-license')
    if (!rawKey) {
      return deps.env.ALLOW_UNLICENSED_VOICE === '0'
        ? { ok: false, status: 402, reason: 'pro required' }
        : { ok: true, plan: 'none' }
    }
    const key = cleanKey(rawKey)
    const instance = cleanText(req.headers.get('x-heykiki-instance') ?? '', 80)
    if (!key || !instance) return { ok: false, status: 402, reason: 'invalid license' }

    // When the server cannot tell the plan, an app that says it is Basic is believed. The header can only lower
    // what a key gets, never raise it.
    const hint: PlanTier = req.headers.get('x-heykiki-plan') === 'basic' ? 'basic' : 'pro'
    const keyHash = sha256(key)
    const answer = (hit: Hit): Entitlement => hit.ok
      ? { ok: true, instance, keyHash, plan: hit.plan ?? hint, trial: hit.trial }
      : { ok: false, status: 402, reason: 'invalid license' }

    const id = `${key}|${instance}`
    const now = deps.now()
    const cached = cache.get(id)
    if (cached && now - cached.at < (cached.ok ? OK_TTL : BAD_TTL)) return answer(cached)

    const ip = ipSubject(deps.clientIp(req), deps.env)
    if (await guessing(ip)) return { ok: false, status: 429, reason: 'slow down' }

    const lookupPromise = deps.lookup(key, instance).then(
      value => ({ ok: true as const, value }),
      error => ({ ok: false as const, error }),
    )
    const [r, lookupSettled] = await Promise.all([
      deps.validate(key, instance),
      lookupPromise,
    ])
    const answered = r && (r.status === 403 || r.status === 404 || (r.status === 200 && typeof r.body?.valid === 'boolean'))
    if (!answered) {
      // Dodo is down, rate-limited or garbled. Only a key it confirmed recently keeps working.
      const known = confirmed.get(id)
      if (known && now - known.at < OUTAGE_GRACE_DAYS * DAY) return answer(known)
      const recalled = await recall(keyHash, instance)
      if (recalled) return answer(recalled)
      return { ok: false, status: 502, reason: 'license check unavailable' }
    }

    const ok = r.status === 200 && r.body?.valid === true
    let plan: PlanTier | null = null
    let trial = false
    if (ok) {
      if (!lookupSettled.ok) throw lookupSettled.error
      const found = lookupSettled.value
      const fields = dodoPlanFields(r.body)
      plan = found?.plan ?? (fields.productId || fields.metadataPlan || fields.entitlement ? resolvePlan(fields) : null)
      trial = found?.trial ?? false
    }
    if (cache.size > 2000) cache.clear()
    if (confirmed.size > 5000) confirmed.clear()
    const hit: Hit = { ok, plan, trial, at: now }
    cache.set(id, hit)
    if (ok) {
      confirmed.set(id, hit)
      await remember(keyHash, instance, hit)
    } else {
      confirmed.delete(id)
      await Promise.all([forget(keyHash, instance), countRefusal(ip)])
    }
    return answer(hit)
  }
}

export const entitlementFor = makeEntitlement({
  validate: (key, instance) => dodoPost('/licenses/validate', { license_key: key, license_key_instance_id: instance }),
  lookup: (key, instanceId) => lookupPlan({ key, instanceId }, { apiKey: process.env.DODO_API_KEY, base: DODO_BASE, fetch }),
  store: () => usageStore(),
  clientIp,
  env: process.env,
  now: Date.now,
})
