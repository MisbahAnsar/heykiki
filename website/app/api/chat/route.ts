import { after } from 'next/server'
import { entitlementFor } from '@/lib/entitlement'
import { clientIp } from '@/lib/ratelimit'
import { handleChat } from '@/lib/chat-handler'
import { usageStore } from '@/lib/usage/store'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'
// A reply is a few hundred tokens: a stream still open after a minute is stuck, and must not run on.
export const maxDuration = 60

/** Lightweight connection/function warm-up ping called when the user starts speaking or typing. */
export async function GET() {
  return new Response(null, { status: 204, headers: { 'cache-control': 'no-store' } })
}

export async function POST(req: Request) {
  return handleChat(req, {
    entitlementFor, clientIp, fetch, env: process.env, usage: await usageStore(),
    requireShared: process.env.NODE_ENV === 'production', later: (work) => after(() => work),
  })
}
