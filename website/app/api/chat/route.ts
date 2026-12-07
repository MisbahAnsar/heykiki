import { entitlementFor } from '@/lib/entitlement'
import { clientIp, rateLimited } from '@/lib/ratelimit'
import { handleChat } from '@/lib/chat-handler'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

export async function POST(req: Request) {
  return handleChat(req, { entitlementFor, rateLimited, clientIp, fetch, env: process.env })
}
