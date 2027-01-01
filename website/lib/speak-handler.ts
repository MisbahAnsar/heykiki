import { json } from './http.ts'
import type { Entitlement } from './entitlement.ts'
import { limitsFor, limitTier, previewVoiceGlobalPerDay, previewVoicePerDay, UNLIMITED_BURST_PER_MINUTE, UNLIMITED_LIMITS, voiceBurstPerMinute } from './limits.ts'
import { isUnlimitedLicense } from './owner-license.ts'
import { isIntroLine, speakFormatFor, speakVoiceId } from './speak.ts'
import { dayKey, ipSubject, limitResponse, nextDay, spend, usageSubject } from './usage/meter.ts'
import type { Counter, UsageStore } from './usage/store.ts'
import { redactSecrets } from './redact.ts'
import { readJson } from './body.ts'

export const SPEAK_MAX_CHARS = 600
/** The app's body is {"text"} of at most 600 characters. */
export const SPEAK_MAX_BODY_BYTES = 16 * 1024
const WINDOW_MS = 60_000
const MAX_PER_WINDOW = 20
const SPEECH_SPEED = 1.25
/** Counter owner for the daily total of all voice previews. */
const PREVIEW_SUBJECT = 'voice-previews'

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
  // Licence and the sentence arrive together, the same way chat already reads the request.
  const [ent, read] = await Promise.all([
    deps.entitlementFor(req),
    readJson(req, SPEAK_MAX_BODY_BYTES),
  ])
  const entMs = Date.now() - entStarted
  if (!ent.ok) return json(ent.status, { error: ent.reason })

  const ip = deps.clientIp(req)
  const unlimited = isUnlimitedLicense(ent.keyHash)
  if (!unlimited && deps.rateLimited('speak', ip, MAX_PER_WINDOW, WINDOW_MS)) return json(429, { error: 'slow down' })

  if (!read.ok) return read.status === 413 ? json(413, { error: 'request is too large' }) : json(400, { error: 'bad request' })
  const body = (read.body ?? {}) as { text?: unknown; voice_id?: unknown }
  const raw = typeof body.text === 'string' ? body.text.trim() : ''
  if (!raw) return json(400, { error: 'text is required' })
  if (raw.length > SPEAK_MAX_CHARS) return json(413, { error: `text is limited to ${SPEAK_MAX_CHARS} characters` })
  // Keys, codes and card numbers are never sent to the voice provider; Kiki says "hidden" instead.
  const text = redactSecrets(raw).replace(/\[REDACTED[^\]]*\]/g, 'hidden')
  const cartesiaVoice = speakVoiceId(body.voice_id, voiceId)

  // Pro speaks anything. Without a licence that includes voice (no key, or Basic), only Kiki's introduction is spoken:
  // the "Hear Kiki" preview. ALLOW_UNLICENSED_VOICE=0 turns previews off for callers with no key; =any lets them say
  // anything again (apps before 1.0.0 (12) had a free voice allowance), still capped per address and per day.
  const licensed = Boolean(req.headers.get('x-heykiki-license'))
  const previewMode = (deps.env.ALLOW_UNLICENSED_VOICE ?? '').trim()
  if (ent.plan !== 'pro') {
    if (!licensed && previewMode === '0') return json(402, { error: 'pro required' })
    if (!isIntroLine(text) && (licensed || previewMode !== 'any')) return json(402, { error: 'pro required' })
  }

  // Characters are what Cartesia bills, so they are what is counted.
  const now = deps.now?.() ?? new Date()
  let refund = async () => {}
  if (ent.plan === 'pro') {
    const tier = limitTier('pro', ent.trial === true)!
    const spent = await spend(deps.usage, usageSubject(ent, ip, deps.env), {
      bucket: 'voice',
      tier,
      limits: unlimited ? UNLIMITED_LIMITS : limitsFor(tier, deps.env),
      amount: text.length,
      burst: { name: 'voice', perMinute: unlimited ? UNLIMITED_BURST_PER_MINUTE : voiceBurstPerMinute(deps.env) },
      now,
    })
    if (!spent.ok) return spent.response
    refund = spent.refund
  } else {
    const expiresAt = nextDay(now).getTime() + 86_400_000
    const mine: Counter = { key: `voice-preview:d:${dayKey(now)}`, amount: text.length, limit: previewVoicePerDay(deps.env), expiresAt }
    // All previews together, so many addresses can't run up the voice bill either.
    const everyone: Counter = { key: `voice-preview-all:d:${dayKey(now)}`, amount: text.length, limit: previewVoiceGlobalPerDay(deps.env), expiresAt }
    const subject = ipSubject(ip, deps.env)
    const result = await deps.usage.consume(subject, [mine])
    if (!result.ok) return limitResponse('voice', 'day', 'preview', now)
    const shared = await deps.usage.consume(PREVIEW_SUBJECT, [everyone])
    if (!shared.ok) {
      await deps.usage.refund(subject, [mine]).catch(() => {})
      return limitResponse('voice', 'day', 'preview', now)
    }
    refund = async () => {
      await deps.usage.refund(subject, [mine]).catch(() => {})
      await deps.usage.refund(PREVIEW_SUBJECT, [everyone]).catch(() => {})
    }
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
