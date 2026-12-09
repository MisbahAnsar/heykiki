import { json } from './http.ts'
import type { Entitlement } from './entitlement.ts'
import { chatPerDay, isPaidPlan } from './plan.ts'
import {
  CHAT_DAY_MS,
  CHAT_MAX_PROMPT,
  CHAT_MINUTE_MS,
  CHAT_PER_MINUTE,
  FREEAI_CHAT_URL,
  chatClientKey,
  chatModel,
  chatUpstreamBody,
  filterChatTools,
} from './chat.ts'

export type ChatDeps = {
  entitlementFor: (req: Request) => Promise<Entitlement>
  rateLimited: (bucket: string, key: string, max: number, windowMs?: number) => boolean
  clientIp: (req: Request) => string
  fetch: typeof fetch
  env: Record<string, string | undefined>
}

export async function handleChat(req: Request, deps: ChatDeps): Promise<Response> {
  const apiKey = (deps.env.FREEAI_API_KEY ?? '').trim()
  if (!apiKey) return json(503, { error: 'chat is not configured' })

  const ent = await deps.entitlementFor(req)
  if (!ent.ok) return json(ent.status, { error: ent.reason })
  if (!isPaidPlan(ent.plan)) return json(402, { error: 'plan required' })

  const ip = deps.clientIp(req)
  const who = chatClientKey(ent, ip)
  if (deps.rateLimited('chat', who, CHAT_PER_MINUTE, CHAT_MINUTE_MS)) return json(429, { error: 'slow down' })
  if (deps.rateLimited('chat-day', who, chatPerDay(ent.plan), CHAT_DAY_MS)) return json(429, { error: 'daily limit' })

  let prompt = ''
  let tools: unknown[] | undefined
  try {
    const body = (await req.json()) as { prompt?: unknown; text?: unknown; tools?: unknown }
    const raw = typeof body.prompt === 'string' ? body.prompt : typeof body.text === 'string' ? body.text : ''
    prompt = raw.trim()
    tools = filterChatTools(body.tools)
  } catch {
    return json(400, { error: 'bad request' })
  }
  if (!prompt) return json(400, { error: 'text is required' })
  if (prompt.length > CHAT_MAX_PROMPT) return json(413, { error: `text is limited to ${CHAT_MAX_PROMPT} characters` })

  const model = chatModel(deps.env)
  const started = Date.now()
  const upstream = await deps.fetch(FREEAI_CHAT_URL, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'content-type': 'application/json',
      accept: 'text/event-stream',
    },
    cache: 'no-store',
    body: JSON.stringify(chatUpstreamBody(prompt, model, tools)),
  }).catch(() => null)

  if (!upstream) return json(502, { error: 'chat service unreachable' })
  if (upstream.status === 429) return json(429, { error: 'slow down' })
  if (!upstream.ok || !upstream.body) return json(502, { error: 'chat service error' })
  console.info(JSON.stringify({
    src: 'chat',
    upstream_headers_ms: Date.now() - started,
    chars: prompt.length,
  }))

  let first = true
  const stream = upstream.body.pipeThrough(new TransformStream<Uint8Array, Uint8Array>({
    transform(chunk, controller) {
      if (first) {
        first = false
        console.info(JSON.stringify({
          src: 'chat',
          upstream_ttfb_ms: Date.now() - started,
          chars: prompt.length,
        }))
      }
      controller.enqueue(chunk)
    },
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
