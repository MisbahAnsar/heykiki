import { json } from './http.ts'
import type { Entitlement } from './entitlement.ts'
import { isPaidPlan } from './plan.ts'
import { burstPerMinute, limitsFor, limitTier } from './limits.ts'
import { spend, usageSubject } from './usage/meter.ts'
import type { UsageStore } from './usage/store.ts'
import { redactSecrets } from './redact.ts'
import { readJson } from './body.ts'
import { modelNamePattern, sanitizeChatStream } from './chat-stream.ts'
import {
  CHAT_MAX_BODY_BYTES,
  CHAT_MAX_PROMPT,
  FREEAI_CHAT_URL,
  LEAK_WINDOWS,
  chatModel,
  chatUpstreamBody,
  cleanContext,
  cleanImage,
  filterChatTools,
  visionTargets,
  type ModelTarget,
} from './chat.ts'

export type ChatDeps = {
  entitlementFor: (req: Request) => Promise<Entitlement>
  clientIp: (req: Request) => string
  fetch: typeof fetch
  env: Record<string, string | undefined>
  usage: UsageStore
  now?: () => Date
}

export async function handleChat(req: Request, deps: ChatDeps): Promise<Response> {
  const apiKey = (deps.env.FREEAI_API_KEY ?? '').trim()
  if (!apiKey) return json(503, { error: 'chat is not configured' })

  const ent = await deps.entitlementFor(req)
  if (!ent.ok) return json(ent.status, { error: ent.reason })
  if (!isPaidPlan(ent.plan)) return json(402, { error: 'plan required' })
  const tier = limitTier(ent.plan, ent.trial === true)!

  // Apps before screen vision send only {prompt, tools}: both extra fields are optional.
  const read = await readJson(req, CHAT_MAX_BODY_BYTES)
  if (!read.ok) return read.status === 413 ? json(413, { error: 'request is too large' }) : json(400, { error: 'bad request' })
  const body = read.body as { prompt?: unknown; text?: unknown; tools?: unknown; context?: unknown; image?: unknown } | null
  if (!body || typeof body !== 'object') return json(400, { error: 'bad request' })
  const raw = typeof body.prompt === 'string' ? body.prompt : typeof body.text === 'string' ? body.text : ''
  const asked = raw.trim()
  if (!asked) return json(400, { error: 'text is required' })
  if (asked.length > CHAT_MAX_PROMPT) return json(413, { error: `text is limited to ${CHAT_MAX_PROMPT} characters` })
  // Keys, tokens and passwords never go to the model provider, whatever the app already removed.
  const prompt = redactSecrets(asked)
  const checked = cleanImage(body.image)
  if (!checked.ok) return json(checked.status, { error: checked.error })
  const image = checked.image
  const context = cleanContext(body.context)
  // With a screenshot or selected text in the request there are no tools: words on a screen must never be able
  // to open a site or start anything on the Mac.
  const tools = image || context?.selection ? undefined : filterChatTools(body.tools)

  const bucket = image ? 'vision' : 'chat'
  const spent = await spend(deps.usage, usageSubject(ent, deps.clientIp(req), deps.env), {
    bucket,
    tier,
    limits: limitsFor(tier, deps.env),
    amount: 1,
    burst: { name: 'chat', perMinute: burstPerMinute(deps.env) },
    now: deps.now?.() ?? new Date(),
  })
  if (!spent.ok) return spent.response

  const targets: ModelTarget[] = image ? visionTargets(deps.env) : [{ url: FREEAI_CHAT_URL, key: apiKey, model: chatModel(deps.env) }]
  const started = Date.now()
  let upstream: Response | null = null
  let model = ''
  for (const target of targets) {
    model = target.model
    upstream = await deps.fetch(target.url, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${target.key}`,
        'content-type': 'application/json',
        accept: 'text/event-stream',
      },
      cache: 'no-store',
      body: JSON.stringify(chatUpstreamBody(prompt, target.model, tools, { context, image })),
    }).catch(() => null)
    if (upstream?.ok && upstream.body) break
  }

  if (!upstream || !upstream.ok || !upstream.body) {
    await spent.refund()
    if (!upstream) return json(502, { error: 'chat service unreachable' })
    if (upstream.status === 429) return json(429, { error: 'slow down' })
    return json(502, { error: 'chat service error' })
  }
  // Sizes and timings only: never the question, the context or the image.
  const log = (event: string) => console.info(JSON.stringify({
    src: 'chat', event, model, bucket, ms: Date.now() - started, chars: prompt.length,
    ...(image ? { image_chars: image.length } : {}),
  }))
  log('upstream_headers')

  let first = true
  const timing = new TransformStream<Uint8Array, Uint8Array>({
    transform(chunk, controller) {
      if (first) {
        first = false
        log('upstream_ttfb')
      }
      controller.enqueue(chunk)
    },
  })
  // Only text, tool calls and the finish reason go back: no model name, ids or reasoning, and no recital of the prompt.
  const stream = upstream.body.pipeThrough(timing).pipeThrough(sanitizeChatStream({
    tools: new Set((tools ?? []).map((t) => t.function.name)),
    leak: LEAK_WINDOWS,
    modelNames: modelNamePattern(targets.map((t) => t.model)),
    onBlocked: () => log('reply_blocked'),
  }))

  return new Response(stream, {
    status: 200,
    headers: {
      'content-type': 'text/event-stream; charset=utf-8',
      'cache-control': 'no-store, no-transform',
      'connection': 'keep-alive',
      'x-accel-buffering': 'no',
    },
  })
}
