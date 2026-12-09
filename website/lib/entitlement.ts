import { cleanKey, cleanText, dodoPost } from '@/lib/dodo'
import { resolvePlanFromDodo, type PlanTier } from '@/lib/plan'

// Who may use the voice server.
//  - A request with a licence key (x-heykiki-license + x-heykiki-instance) must validate with Dodo.
//  - A request without one is a free user: the app uses it for Kiki's introduction and the "Hear Kiki" preview, so it
//    stays allowed (rate limited, 600 characters). Set ALLOW_UNLICENSED_VOICE=0 to refuse it.
const cache = new Map<string, { ok: boolean; plan?: PlanTier; at: number }>()
const OK_TTL = 5 * 60_000
const BAD_TTL = 60_000

// `instance` is set only when Dodo actually confirmed the licence (fresh or cached). Free users and the
// Dodo-outage pass have no instance, so callers must not trust a client-sent instance id for them.
export type Entitlement =
  | { ok: true; plan: PlanTier; instance?: string }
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

  const id = `${key}|${instance}`
  const hit = cache.get(id)
  if (hit && Date.now() - hit.at < (hit.ok ? OK_TTL : BAD_TTL)) {
    return hit.ok ? { ok: true, instance, plan: hit.plan ?? 'pro' } : { ok: false, status: 402, reason: 'invalid license' }
  }

  const r = await dodoPost('/licenses/validate', { license_key: key, license_key_instance_id: instance })
  if (!r || r.status >= 500 || (r.status !== 200 && r.status !== 403 && r.status !== 404)) {
    // Dodo unreachable: do not punish a paying customer for our outage.
    return { ok: true, plan: 'pro' }
  }
  const ok = r.status === 200 && r.body?.valid === true
  // Valid but unknown product / no plan field → Pro (grandfather).
  const plan = ok ? resolvePlanFromDodo(r.body).plan : undefined
  if (cache.size > 2000) cache.clear()
  cache.set(id, { ok, plan, at: Date.now() })
  return ok ? { ok: true, instance, plan: plan ?? 'pro' } : { ok: false, status: 402, reason: 'invalid license' }
}
