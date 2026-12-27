import { entitlementFor } from '@/lib/entitlement'
import { clientIp, rateLimited } from '@/lib/ratelimit'
import { handleSpeak } from '@/lib/speak-handler'
import { usageStore } from '@/lib/usage/store'

// HeyKiki's voice server: the app sends text, this turns it into Kiki's voice with Cartesia.
// The Cartesia key lives only in this server's environment (never in the app or the repo).
// Cartesia POST /tts/bytes streams the body as audio is generated; we pass that stream through
// as raw PCM (when the app asks for it) so the Mac can start playback at time-to-first-byte.
export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

/** Lightweight connection/function warm-up ping so TTS avoids a cold start. */
export async function GET() {
  return new Response(null, { status: 204, headers: { 'cache-control': 'no-store' } })
}

export async function POST(req: Request) {
  return handleSpeak(req, { entitlementFor, rateLimited, clientIp, fetch, env: process.env, usage: await usageStore() })
}
