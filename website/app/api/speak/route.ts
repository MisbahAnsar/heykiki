import { entitlementFor } from '@/lib/entitlement'
import { json } from '@/lib/http'
import { clientIp, rateLimited } from '@/lib/ratelimit'
import { speakFormatFor, speakVoiceId } from '@/lib/speak'

// HeyKiki's voice server: the app sends text, this turns it into Kiki's voice with Cartesia.
// The Cartesia key lives only in this server's environment (never in the app or the repo).
// Cartesia POST /tts/bytes streams the body as audio is generated; we pass that stream through
// as raw PCM (when the app asks for it) so the Mac can start playback at time-to-first-byte.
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

  const entStarted = Date.now()
  const ent = await entitlementFor(req)
  const entMs = Date.now() - entStarted
  if (!ent.ok) return json(ent.status, { error: ent.reason })
  // Pro speaks. Unlicensed website previews (no license header) stay allowed unless ALLOW_UNLICENSED_VOICE=0.
  // A Basic license is 402.
  const unlicensedPreview = !req.headers.get('x-heykiki-license') && process.env.ALLOW_UNLICENSED_VOICE !== '0'
  if (ent.plan !== 'pro' && !unlicensedPreview) return json(402, { error: 'pro required' })

  if (rateLimited('speak', clientIp(req), MAX_PER_WINDOW, WINDOW_MS)) return json(429, { error: 'slow down' })

  let text = ''
  let requestedVoice: unknown
  try {
    const body = (await req.json()) as { text?: unknown; voice_id?: unknown }
    text = typeof body.text === 'string' ? body.text.trim() : ''
    requestedVoice = body.voice_id
  } catch {
    return json(400, { error: 'bad request' })
  }
  if (!text) return json(400, { error: 'text is required' })
  if (text.length > MAX_CHARS) return json(413, { error: `text is limited to ${MAX_CHARS} characters` })
  const cartesiaVoice = speakVoiceId(requestedVoice, voiceId)

  const format = speakFormatFor(req.headers)
  const cartesiaStarted = Date.now()
  const upstream = await fetch('https://api.cartesia.ai/tts/bytes', {
    method: 'POST',
    headers: { 'X-API-Key': apiKey, 'Cartesia-Version': '2025-04-16', 'content-type': 'application/json' },
    body: JSON.stringify({
      model_id: 'sonic-3',
      transcript: text,
      voice: { mode: 'id', id: cartesiaVoice },
      // 25% faster than the voice's natural pace (1.0). Kept at 1.25 on purpose: faster starts to sound rushed.
      generation_config: { speed: SPEECH_SPEED },
      output_format: format.output,
    }),
  }).catch(() => null)

  const cartesiaTtfbMs = Date.now() - cartesiaStarted
  if (!upstream) return json(502, { error: 'voice service unreachable' })
  if (!upstream.ok || !upstream.body) return json(502, { error: 'voice service error' })

  let firstByte = true
  const stream = upstream.body.pipeThrough(new TransformStream<Uint8Array, Uint8Array>({
    transform(chunk, controller) {
      if (firstByte) {
        firstByte = false
        console.info(JSON.stringify({
          src: 'speak',
          ent_ms: entMs,
          cartesia_ttfb_ms: cartesiaTtfbMs,
          first_byte_ms: Date.now() - cartesiaStarted,
          chars: text.length,
        }))
      }
      controller.enqueue(chunk)
    },
  }))

  return new Response(stream, {
    status: 200,
    headers: {
      'content-type': format.contentType,
      'cache-control': 'no-store',
      'x-accel-buffering': 'no',
    },
  })
}
