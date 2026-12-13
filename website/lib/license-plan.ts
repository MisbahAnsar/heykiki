// Which plan a licence key is, and whether it is still in the 7-day trial.
//
// Dodo's /licenses/validate only answers {valid: true}, so the plan has to come from its management API
// (needs DODO_API_KEY): activation → licence key → subscription. Without the API key this returns null and the
// callers keep what they already know.
import { PRODUCT_IDS, resolvePlan } from './plan.ts'

export type PlanLookup = { plan: 'basic' | 'pro'; trial: boolean; productId: string | null }

/** The old $9.99 Pro used the product that is now Basic monthly. Keys bought before the split stay Pro. */
export const LEGACY_PRO_CUTOFF = '2026-12-10T00:00:00Z'

type Json = Record<string, unknown>
const text = (v: unknown) => (typeof v === 'string' && v.trim() ? v.trim() : null)

export function inTrial(subscription: Json | null, now: Date): boolean {
  if (!subscription) return false
  const days = Number(subscription.trial_period_days ?? 0)
  const started = Date.parse(String(subscription.created_at ?? ''))
  return days > 0 && Number.isFinite(started) && now.getTime() < started + days * 86_400_000
}

/** `subscription` wins over the key for the product, so a plan change takes effect. */
export function planFromRecords(licenseKey: Json, subscription: Json | null, now: Date): PlanLookup | null {
  const productId = text(subscription?.product_id) ?? text(licenseKey.product_id)
  if (!productId) return null
  const known = [PRODUCT_IDS.basicMonthly, PRODUCT_IDS.basicYearly, PRODUCT_IDS.proMonthly, PRODUCT_IDS.proYearly] as string[]
  const metadata = (subscription?.metadata ?? null) as Json | null
  const metadataPlan = text(metadata?.plan)
  if (!known.includes(productId) && !metadataPlan) return null
  let plan = resolvePlan({ productId, metadataPlan }) === 'basic' ? 'basic' as const : 'pro' as const
  const bought = Date.parse(String(licenseKey.created_at ?? ''))
  if (plan === 'basic' && productId === PRODUCT_IDS.legacyPro && Number.isFinite(bought) && bought < Date.parse(LEGACY_PRO_CUTOFF)) {
    plan = 'pro'
  }
  return { plan, trial: plan === 'pro' && inTrial(subscription, now), productId }
}

export type LookupDeps = { apiKey: string | undefined; base: string; fetch: typeof fetch; now?: Date }

export async function lookupPlan(input: { key: string; instanceId: string }, deps: LookupDeps): Promise<PlanLookup | null> {
  const apiKey = (deps.apiKey ?? '').trim()
  if (!apiKey || !input.instanceId) return null
  const get = async (path: string): Promise<Json | null> => {
    const res = await deps.fetch(`${deps.base}${path}`, {
      headers: { Authorization: `Bearer ${apiKey}` }, cache: 'no-store', signal: AbortSignal.timeout(6_000),
    })
    return res.ok ? ((await res.json()) as Json) : null
  }
  try {
    const instance = await get(`/license_key_instances/${encodeURIComponent(input.instanceId)}`)
    const keyId = text(instance?.license_key_id)
    if (!keyId) return null
    const licenseKey = await get(`/license_keys/${encodeURIComponent(keyId)}`)
    // The activation must belong to the key that was sent, or one key could borrow another's plan.
    if (!licenseKey || text(licenseKey.key) !== input.key) return null
    const subscriptionId = text(licenseKey.subscription_id)
    const subscription = subscriptionId ? await get(`/subscriptions/${encodeURIComponent(subscriptionId)}`) : null
    return planFromRecords(licenseKey, subscription, deps.now ?? new Date())
  } catch {
    return null
  }
}
