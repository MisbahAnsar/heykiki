import { entitlementFor } from '@/lib/entitlement'
import { json } from '@/lib/http'
import { clientIp, rateLimited } from '@/lib/ratelimit'

// HeyKiki's voice server: the app sends text, this turns it into Kiki's voice with Cartesia.
// The Cartesia key lives only in this server's environment (never in the app or the repo).
export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

const MAX_CHARS = 600
const WINDOW_MS = 60_000
const MAX_PER_WINDOW = 20
const SPEECH_SPEED = 1.25

export async function POST(req: Request) {
  const apiKey = process.env.CARTESIA_API_KEY
  const voiceId = process.env.CARTESIA_VOICE_ID
  if (!apiKey || !voiceId) return json(503, { error: 'voice is not configured' })
  const ent = await entitlementFor(req)
  if (!ent.ok) return json(ent.status, { error: ent.reason })

  if (rateLimited('speak', clientIp(req), MAX_PER_WINDOW, WINDOW_MS)) return json(429, { error: 'slow down' })

  let text = ''
  try {
    const body = (await req.json()) as { text?: unknown }
    text = typeof body.text === 'string' ? body.text.trim() : ''
  } catch {
    return json(400, { error: 'bad request' })
  }
  if (!text) return json(400, { error: 'text is required' })
  if (text.length > MAX_CHARS) return json(413, { error: `text is limited to ${MAX_CHARS} characters` })

  const upstream = await fetch('https://api.cartesia.ai/tts/bytes', {
    method: 'POST',
    headers: { 'X-API-Key': apiKey, 'Cartesia-Version': '2025-04-16', 'content-type': 'application/json' },
    body: JSON.stringify({
      model_id: 'sonic-3',
      transcript: text,
      voice: { mode: 'id', id: voiceId },
      // 25% faster than the voice's natural pace (1.0). Kept at 1.25 on purpose: faster starts to sound rushed.
      generation_config: { speed: SPEECH_SPEED },
      output_format: { container: 'wav', encoding: 'pcm_s16le', sample_rate: 24000 },
    }),
  }).catch(() => null)

  if (!upstream) return json(502, { error: 'voice service unreachable' })
  if (!upstream.ok) return json(502, { error: 'voice service error' })
  return new Response(upstream.body, { status: 200, headers: { 'content-type': 'audio/wav', 'cache-control': 'no-store' } })
}
