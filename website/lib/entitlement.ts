import { cleanKey, cleanText, DODO_BASE, dodoPost } from '@/lib/dodo'
import { lookupPlan } from '@/lib/license-plan'
import { dodoPlanFields, resolvePlan, type PlanTier } from '@/lib/plan'
import { sha256 } from '@/lib/usage/meter'

// Who may use the voice server.
//  - A request with a licence key (x-heykiki-license + x-heykiki-instance) must validate with Dodo.
//  - A request without one is a free user: the app uses it for Kiki's introduction and the "Hear Kiki" preview, so it
//    stays allowed (rate limited, 600 characters). Set ALLOW_UNLICENSED_VOICE=0 to refuse it.
type Hit = { ok: boolean; plan: PlanTier | null; trial: boolean; at: number }
const cache = new Map<string, Hit>()
const OK_TTL = 5 * 60_000
const BAD_TTL = 60_000

// `instance` and `keyHash` are set only when Dodo actually confirmed the licence (fresh or cached). Free users and
// the Dodo-outage pass have neither, so callers must not trust a client-sent instance id for them.
export type Entitlement =
  | { ok: true; plan: PlanTier; instance?: string; keyHash?: string; trial?: boolean }
  | { ok: false; status: number; reason: string }

export async function entitlementFor(req: Request): Promise<Entitlement> {
  const rawKey = req.headers.get('x-heykiki-license')
  if (!rawKey) {
    return process.env.ALLOW_UNLICENSED_VOICE === '0'
      ? { ok: false, status: 402, reason: 'pro required' }
      : { ok: true, plan: 'none' }
  }
  const key = cleanKey(rawKey)
  const instance = cleanText(req.headers.get('x-heykiki-instance') ?? '', 80)
  if (!key || !instance) return { ok: false, status: 402, reason: 'invalid license' }

  // When the server cannot tell the plan, an app that says it is Basic is believed. The header can only lower
  // what a key gets, never raise it.
  const hint: PlanTier = req.headers.get('x-heykiki-plan') === 'basic' ? 'basic' : 'pro'
  const answer = (hit: Hit): Entitlement => hit.ok
    ? { ok: true, instance, keyHash: sha256(key), plan: hit.plan ?? hint, trial: hit.trial }
    : { ok: false, status: 402, reason: 'invalid license' }

  const id = `${key}|${instance}`
  const cached = cache.get(id)
  if (cached && Date.now() - cached.at < (cached.ok ? OK_TTL : BAD_TTL)) return answer(cached)

  const r = await dodoPost('/licenses/validate', { license_key: key, license_key_instance_id: instance })
  if (!r || r.status >= 500 || (r.status !== 200 && r.status !== 403 && r.status !== 404)) {
    // Dodo unreachable: do not punish a paying customer for our outage.
    return { ok: true, plan: hint }
  }
  const ok = r.status === 200 && r.body?.valid === true
  let plan: PlanTier | null = null
  let trial = false
  if (ok) {
    const found = await lookupPlan({ key, instanceId: instance }, { apiKey: process.env.DODO_API_KEY, base: DODO_BASE, fetch })
    const fields = dodoPlanFields(r.body)
    plan = found?.plan ?? (fields.productId || fields.metadataPlan || fields.entitlement ? resolvePlan(fields) : null)
    trial = found?.trial ?? false
  }
  if (cache.size > 2000) cache.clear()
  const hit: Hit = { ok, plan, trial, at: Date.now() }
  cache.set(id, hit)
  return answer(hit)
}
