import { json } from './http.ts'
import type { Entitlement } from './entitlement.ts'
import { limitsFor, limitTier, previewVoicePerDay, voiceBurstPerMinute } from './limits.ts'
import { speakFormatFor, speakVoiceId } from './speak.ts'
import { dayKey, ipSubject, limitResponse, nextDay, spend, usageSubject } from './usage/meter.ts'
import type { UsageStore } from './usage/store.ts'

export const SPEAK_MAX_CHARS = 600
const WINDOW_MS = 60_000
const MAX_PER_WINDOW = 20
const SPEECH_SPEED = 1.25

export type SpeakDeps = {
  entitlementFor: (req: Request) => Promise<Entitlement>
  rateLimited: (bucket: string, key: string, max: number, windowMs?: number) => boolean
  clientIp: (req: Request) => string
  fetch: typeof fetch
  env: Record<string, string | undefined>
  usage: UsageStore
  now?: () => Date
}

export async function handleSpeak(req: Request, deps: SpeakDeps): Promise<Response> {
  const apiKey = deps.env.CARTESIA_API_KEY
  const voiceId = deps.env.CARTESIA_VOICE_ID
  if (!apiKey || !voiceId) return json(503, { error: 'voice is not configured' })

  const entStarted = Date.now()
  const ent = await deps.entitlementFor(req)
  const entMs = Date.now() - entStarted
  if (!ent.ok) return json(ent.status, { error: ent.reason })
  // Pro speaks. Unlicensed website previews (no license header) stay allowed unless ALLOW_UNLICENSED_VOICE=0.
  // A Basic license is 402.
  const unlicensedPreview = !req.headers.get('x-heykiki-license') && deps.env.ALLOW_UNLICENSED_VOICE !== '0'
  if (ent.plan !== 'pro' && !unlicensedPreview) return json(402, { error: 'pro required' })

  const ip = deps.clientIp(req)
  if (deps.rateLimited('speak', ip, MAX_PER_WINDOW, WINDOW_MS)) return json(429, { error: 'slow down' })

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
  if (text.length > SPEAK_MAX_CHARS) return json(413, { error: `text is limited to ${SPEAK_MAX_CHARS} characters` })
  const cartesiaVoice = speakVoiceId(requestedVoice, voiceId)

  // Characters are what Cartesia bills, so they are what is counted.
  const now = deps.now?.() ?? new Date()
  let refund = async () => {}
  if (ent.plan === 'pro') {
    const tier = limitTier('pro', ent.trial === true)!
    const spent = await spend(deps.usage, usageSubject(ent, ip, deps.env), {
      bucket: 'voice',
      tier,
      limits: limitsFor(tier, deps.env),
      amount: text.length,
      burst: { name: 'voice', perMinute: voiceBurstPerMinute(deps.env) },
      now,
    })
    if (!spent.ok) return spent.response
    refund = spent.refund
  } else {
    const counter = {
      key: `voice-preview:d:${dayKey(now)}`, amount: text.length, limit: previewVoicePerDay(deps.env),
      expiresAt: nextDay(now).getTime() + 86_400_000,
    }
    const subject = ipSubject(ip, deps.env)
    const result = await deps.usage.consume(subject, [counter])
    if (!result.ok) return limitResponse('voice', 'day', 'preview', now)
    refund = () => deps.usage.refund(subject, [counter]).catch(() => {})
  }

  const format = speakFormatFor(req.headers)
  const cartesiaStarted = Date.now()
  const upstream = await deps.fetch('https://api.cartesia.ai/tts/bytes', {
    method: 'POST',
    headers: { 'X-API-Key': apiKey, 'Cartesia-Version': '2025-04-16', 'content-type': 'application/json' },
    body: JSON.stringify({
      model_id: 'sonic-3',
      transcript: text,
      language: 'en',
      voice: { mode: 'id', id: cartesiaVoice },
      // 25% faster than the voice's natural pace (1.0). Kept at 1.25 on purpose: faster starts to sound rushed.
      generation_config: { speed: SPEECH_SPEED },
      output_format: format.output,
    }),
  }).catch(() => null)

  const cartesiaTtfbMs = Date.now() - cartesiaStarted
  if (!upstream || !upstream.ok || !upstream.body) {
    await refund()
    return json(502, { error: upstream ? 'voice service error' : 'voice service unreachable' })
  }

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
