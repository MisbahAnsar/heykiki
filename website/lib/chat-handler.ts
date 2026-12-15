import { json } from './http.ts'
import type { Entitlement } from './entitlement.ts'
import { isPaidPlan } from './plan.ts'
import { burstPerMinute, globalChatCaps, limitsFor, limitTier, SCREEN_VISION_ENABLED } from './limits.ts'
import { periodCounters, spend, usageSubject } from './usage/meter.ts'
import type { UsageStore } from './usage/store.ts'
import { redactSecrets } from './redact.ts'
import { readJson } from './body.ts'
import { modelNamePattern, sanitizeChatStream } from './chat-stream.ts'
import {
  CHAT_MAX_BODY_BYTES,
  CHAT_MAX_PROMPT,
  LEAK_WINDOWS,
  chatUpstreamBody,
  cleanContext,
  cleanImage,
  filterChatTools,
  openAIConfig,
  sseUsage,
} from './chat.ts'

export type ChatDeps = {
  entitlementFor: (req: Request) => Promise<Entitlement>
  clientIp: (req: Request) => string
  fetch: typeof fetch
  env: Record<string, string | undefined>
  usage: UsageStore
  now?: () => Date
  /**
   * Production: count only in the shared database and refuse (503) when it can't be reached or isn't set up, so
   * OpenAI is never called on a count that each server instance keeps for itself. Off for tests and local use.
   */
  requireShared?: boolean
}

export async function handleChat(req: Request, deps: ChatDeps): Promise<Response> {
  // Before anything is counted: without a key nothing is spent.
  const target = openAIConfig(deps.env)
  if (!target) return json(503, { error: 'chat is not configured' })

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
  // While screen vision is paused the picture is dropped here: it is checked for size and shape, then never forwarded.
  const image = SCREEN_VISION_ENABLED ? checked.image : undefined
  const context = cleanContext(body.context)
  // With a screenshot or selected text in the request there are no tools: words on a screen must never be able
  // to open a site or start anything on the Mac.
  const assist = Boolean(checked.image || context?.selection)
  const tools = assist ? undefined : filterChatTools(body.tools)

  const bucket = image ? 'vision' : 'chat'
  const now = deps.now?.() ?? new Date()
  const store = deps.requireShared ? deps.usage.strict : deps.usage
  if (!store) return json(503, { error: 'chat is paused' })
  const subject = usageSubject(ent, deps.clientIp(req), deps.env)
  let spent: Awaited<ReturnType<typeof spend>>
  try {
    spent = await spend(store, subject, {
      bucket,
      tier,
      limits: limitsFor(tier, deps.env),
      amount: 1,
      burst: { name: 'chat', perMinute: burstPerMinute(deps.env) },
      now,
    })
  } catch {
    // Can't tell what this licence has used: nothing goes to OpenAI.
    return json(503, { error: 'chat is paused' })
  }
  if (!spent.ok) return spent.response

  // Everybody together: the last line of defence for the OpenAI bill. A full ceiling gives this request back.
  const everyone = globalChatCaps(deps.env)
  const ceiling = periodCounters('chat', 1, everyone, now)
  const total = await store.consume('global', ceiling).catch(() => null)
  const giveBack = () => Promise.all([spent.refund(), total?.ok ? store.refund('global', ceiling).catch(() => {}) : undefined])
  if (!total) { await spent.refund(); return json(503, { error: 'chat is paused' }) }
  if (!total.ok) { await spent.refund(); return json(429, { error: 'chat is busy' }) }

  const model = target.model
  const started = Date.now()
  const upstream = await deps.fetch(target.url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${target.key}`,
      'content-type': 'application/json',
      accept: 'text/event-stream',
    },
    cache: 'no-store',
    // The app closing the connection stops the model too, so nobody is billed for an answer nobody reads.
    signal: req.signal,
    body: JSON.stringify(chatUpstreamBody(prompt, model, tools, { context, image, assist })),
  }).catch(() => null)

  if (!upstream || !upstream.ok || !upstream.body) {
    await giveBack()
    if (!upstream) return json(502, { error: 'chat service unreachable' })
    if (upstream.status === 429) return json(429, { error: 'slow down' })
    return json(502, { error: 'chat service error' })
  }
  // Sizes, timings and token counts only: never the question, the context or the image.
  const log = (event: string, numbers: Record<string, number> = {}) => console.info(JSON.stringify({
    src: 'chat', event, model, bucket, ms: Date.now() - started, chars: prompt.length,
    ...(image ? { image_chars: image.length } : {}),
    ...numbers,
  }))
  log('upstream_headers')

  let first = true
  let line = ''
  const decoder = new TextDecoder()
  const timing = new TransformStream<Uint8Array, Uint8Array>({
    transform(chunk, controller) {
      if (first) {
        first = false
        log('upstream_ttfb')
      }
      // The token counts come in the last chunk before [DONE]; the sanitizer below never forwards it.
      const lines = (line + decoder.decode(chunk, { stream: true })).split('\n')
      line = lines.pop() ?? ''
      for (const l of lines) {
        const usage = sseUsage(l)
        if (usage) log('usage', usage)
      }
      controller.enqueue(chunk)
    },
  })
  // Only text, tool calls and the finish reason go back: no model name, ids or reasoning, and no recital of the prompt.
  const stream = upstream.body.pipeThrough(timing).pipeThrough(sanitizeChatStream({
    tools: new Set((tools ?? []).map((t) => t.function.name)),
    leak: LEAK_WINDOWS,
    modelNames: modelNamePattern([model]),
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
