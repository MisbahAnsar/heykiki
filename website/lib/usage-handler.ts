import { json } from './http.ts'
import type { Entitlement } from './entitlement.ts'
import { limitsFor, limitTier, UNLIMITED_LIMITS } from './limits.ts'
import { isUnlimitedLicense } from './owner-license.ts'
import { usageSubject, usageSummary } from './usage/meter.ts'
import type { UsageStore } from './usage/store.ts'

export type UsageDeps = {
  entitlementFor: (req: Request) => Promise<Entitlement>
  rateLimited: (bucket: string, key: string, max: number, windowMs?: number) => boolean
  clientIp: (req: Request) => string
  env: Record<string, string | undefined>
  usage: UsageStore
  now?: () => Date
}

/** Today's and this month's usage for the licence in the request headers. Counts nothing itself. */
export async function handleUsage(req: Request, deps: UsageDeps): Promise<Response> {
  const ip = deps.clientIp(req)
  if (deps.rateLimited('usage', ip, 30, 60_000)) return json(429, { error: 'slow down' })
  if (!req.headers.get('x-heykiki-license')) return json(401, { error: 'license required' })
  const ent = await deps.entitlementFor(req)
  if (!ent.ok) return json(ent.status, { error: ent.reason })
  const tier = limitTier(ent.plan, ent.trial === true)
  if (!tier) return json(402, { error: 'plan required' })
  const unlimited = isUnlimitedLicense(ent.keyHash)
  const buckets = await usageSummary(deps.usage, usageSubject(ent, ip, deps.env), unlimited ? UNLIMITED_LIMITS : limitsFor(tier, deps.env), deps.now?.() ?? new Date())
  return json(200, { plan: ent.plan, trial: unlimited ? false : tier === 'trial', unlimited, buckets })
}
