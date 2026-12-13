import { entitlementFor } from '@/lib/entitlement'
import { clientIp } from '@/lib/ratelimit'
import { handleChat } from '@/lib/chat-handler'
import { usageStore } from '@/lib/usage/store'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

export async function POST(req: Request) {
  return handleChat(req, { entitlementFor, clientIp, fetch, env: process.env, usage: await usageStore() })
}
