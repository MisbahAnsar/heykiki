import { entitlementFor } from '@/lib/entitlement'
import { clientIp, rateLimited } from '@/lib/ratelimit'
import { handleUsage } from '@/lib/usage-handler'
import { usageStore } from '@/lib/usage/store'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

export async function GET(req: Request) {
  return handleUsage(req, { entitlementFor, rateLimited, clientIp, env: process.env, usage: await usageStore() })
}
