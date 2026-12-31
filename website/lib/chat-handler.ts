import { json } from './http.ts'
import type { Entitlement } from './entitlement.ts'
import { isPaidPlan } from './plan.ts'
import { burstPerMinute, globalChatCaps, globalSearchCaps, limitsFor, limitTier, SCREEN_VISION_ENABLED, UNLIMITED_BURST_PER_MINUTE, UNLIMITED_LIMITS } from './limits.ts'
import { isUnlimitedLicense } from './owner-license.ts'
import { periodCounters, spend, takeLookUp, usageSubject } from './usage/meter.ts'
import type { UsageStore } from './usage/store.ts'
import { redactSecrets } from './redact.ts'
import { readJson } from './body.ts'
import { askKind, effortFor, mayNeedWeb, newQuestion } from './chat-effort.ts'
import { placeFrom } from './chat-lookup.ts'
import { logCode, responsesToChat } from './chat-responses.ts'
import { modelNamePattern, sanitizeChatStream } from './chat-stream.ts'
import {
  CHAT_MAX_BODY_BYTES,
  CHAT_MAX_PROMPT,
  LEAK_WINDOWS,
  chatUpstreamBody,
  cleanContext,
  cleanImage,
  filterChatTools,
  maxReplyChars,
  openAIConfig,
} from './chat.ts'

/** An app that says it waits at least this many seconds for the first word can have the hard questions thought through. */
const PATIENT_SECONDS = 20

/**
 * Tells the app how it stands with web look-ups for this question: "on" (she could have looked it up), or "day" or "month"
 * when the plan's look-ups for it are used up. Missing: the question had no use for them, or they are off.
 */
export const LOOKUPS_HEADER = 'x-heykiki-lookups'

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
  /** Lets the host finish this after the reply has ended (Next's `after`): a server may be put to sleep right then. */
  later?: (work: Promise<void>) => void
}

/** The same stream, and `done` once when it is over: at its end, when it breaks, or when the app goes away. */
function whenOver(stream: ReadableStream<Uint8Array>, done: () => void): ReadableStream<Uint8Array> {
  const reader = stream.getReader()
  let over = false
  const end = () => { if (!over) { over = true; done() } }
  return new ReadableStream<Uint8Array>({
    async pull(out) {
      try {
        const next = await reader.read()
        if (!next.done) return out.enqueue(next.value)
        end()
        out.close()
      } catch (e) {
        end()
        out.error(e)
      }
    },
    cancel(reason) {
      end()
      return reader.cancel(reason)
    },
  })
}

export async function handleChat(req: Request, deps: ChatDeps): Promise<Response> {
  // Before anything is counted: without a key nothing is spent.
  const target = openAIConfig(deps.env)
  if (!target) return json(503, { error: 'chat is not configured' })

  // Overlap licence check and request JSON parsing; status code precedence stays identical.
  const [ent, read] = await Promise.all([
    deps.entitlementFor(req),
    readJson(req, CHAT_MAX_BODY_BYTES),
  ])
  if (!ent.ok) return json(ent.status, { error: ent.reason })
  if (!isPaidPlan(ent.plan)) return json(402, { error: 'plan required' })
  const tier = limitTier(ent.plan, ent.trial === true)!

  // Older apps send only {prompt, tools}: every other field is optional.
  if (!read.ok) return read.status === 413 ? json(413, { error: 'request is too large' }) : json(400, { error: 'bad request' })
  const body = read.body as { prompt?: unknown; text?: unknown; tools?: unknown; context?: unknown; image?: unknown; waits?: unknown; search?: unknown } | null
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
  const question = newQuestion(prompt)
  const patient = typeof body.waits === 'number' && body.waits >= PATIENT_SECONDS
  // Only for an app that can show the pages an answer came from (OpenAI requires that), and never when anything from the
  // screen came along (selected text, a tab's title): those words stay out of web searches.
  const wantsWeb = body.search === true && !assist && !context && mayNeedWeb(question)

  const bucket = image ? 'vision' : 'chat'
  const now = deps.now?.() ?? new Date()
  const store = deps.requireShared ? deps.usage.strict : deps.usage
  if (!store) return json(503, { error: 'chat is paused' })
  const subject = usageSubject(ent, deps.clientIp(req), deps.env)
  const unlimited = isUnlimitedLicense(ent.keyHash)
  const limits = unlimited ? UNLIMITED_LIMITS : limitsFor(tier, deps.env)
  // Per-licence metering, global ceiling, and optional web-lookup reservation run in one parallel round-trip
  // so every chat saves a full DB round-trip before calling OpenAI. If any check fails, the others are refunded.
  const everyone = globalChatCaps(deps.env)
  const ceiling = periodCounters('chat', 1, everyone, now)
  const [spent, total, lookUp] = await Promise.all([
    spend(store, subject, {
      bucket,
      tier,
      limits,
      amount: 1,
      burst: { name: 'chat', perMinute: unlimited ? UNLIMITED_BURST_PER_MINUTE : burstPerMinute(deps.env) },
      now,
    }).catch(() => null),
    store.consume('global', ceiling).catch(() => null),
    wantsWeb ? takeLookUp(store, subject, limits.search, globalSearchCaps(deps.env), now) : undefined,
  ])
  const returnLookUp = async () => { if (lookUp?.ok) await lookUp.giveBack() }
  const refundGlobal = () => (total?.ok ? store.refund('global', ceiling).catch(() => {}) : undefined)
  const giveBack = () => Promise.all([spent?.ok ? spent.refund() : undefined, refundGlobal(), returnLookUp()])
  if (!spent) {
    await Promise.all([refundGlobal(), returnLookUp()])
    // Can't tell what this licence has used: nothing goes to OpenAI.
    return json(503, { error: 'chat is paused' })
  }
  if (!spent.ok) {
    await Promise.all([refundGlobal(), returnLookUp()])
    return spent.response
  }
  if (!total) { await giveBack(); return json(503, { error: 'chat is paused' }) }
  if (!total.ok) { await giveBack(); return json(429, { error: 'chat is busy' }) }

  const model = target.model
  const started = Date.now()
  let web = lookUp?.ok === true
  let kind = askKind(question, { tools: Boolean(tools), web })
  let effort = effortFor(kind, deps.env, patient)
  const ask = () => deps.fetch(target.url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${target.key}`,
      'content-type': 'application/json',
      accept: 'text/event-stream',
    },
    cache: 'no-store',
    // The app closing the connection stops the model too, so nobody is billed for an answer nobody reads.
    signal: req.signal,
    body: JSON.stringify(chatUpstreamBody(prompt, model, tools, { context, image, assist, effort, web: web ? { place: placeFrom(req.headers, question) } : undefined })),
  }).catch(() => null)
  // Why, as OpenAI's own codes (its message can quote the request, so that stays out).
  const logError = async (event: string, res: Response | null) => {
    const why = res ? ((await res.json().catch(() => null)) as { error?: { code?: unknown; param?: unknown } } | null)?.error : undefined
    console.error(JSON.stringify({
      src: 'chat', event, model, effort, ms: Date.now() - started, status: res?.status ?? 0, code: logCode(why?.code), param: logCode(why?.param),
    }))
  }

  let upstream = await ask()
  if (web && upstream?.status === 400) {
    // Not every model or thinking level can search. An answer without it beats none, and a refused request isn't billed.
    await Promise.all([logError('search_refused', upstream), returnLookUp()])
    web = false
    kind = askKind(question, { tools: Boolean(tools), web })
    effort = effortFor(kind, deps.env, patient)
    upstream = await ask()
  }

  if (!upstream || !upstream.ok || !upstream.body) {
    await Promise.all([giveBack(), logError('upstream_error', upstream)])
    if (!upstream) return json(502, { error: 'chat service unreachable' })
    if (upstream.status === 429) return json(429, { error: 'slow down' })
    return json(502, { error: 'chat service error' })
  }
  const lookUps = web ? 'on' : lookUp && !lookUp.ok ? lookUp.period : undefined
  // Sizes, timings, token counts and codes only: never the question, the context or the image. `first_word` is how long
  // the user waited, `usage` when the reply was complete.
  const log = (event: string, more: Record<string, number | string> = {}) => console.info(JSON.stringify({
    src: 'chat', event, model, bucket, kind, effort, ms: Date.now() - started, chars: prompt.length,
    ...(image ? { image_chars: image.length } : {}),
    ...(lookUps ? { web: lookUps } : {}),
    ...more,
  }))
  log('upstream_headers')

  let searched = false
  // Only text, tool calls, the pages she looked up and the finish reason go back: no model name, ids or reasoning, and no
  // recital of the prompt.
  let stream = upstream.body.pipeThrough(responsesToChat({
    maxText: maxReplyChars(assist),
    onFirst: () => log('first_word'),
    onLookUp: () => { searched = true; log('looking_up') },
    onUsage: (tokens) => log('usage', tokens),
    onTrouble: (code) => log('cut_short', { code }),
  })).pipeThrough(sanitizeChatStream({
    tools: new Set((tools ?? []).map((t) => t.function.name)),
    leak: LEAK_WINDOWS,
    modelNames: modelNamePattern([model]),
    onBlocked: () => log('reply_blocked'),
  }))
  if (web) {
    // She didn't need the web after all: that look-up goes back.
    const settled = new Promise<void>((resolve) => {
      stream = whenOver(stream, () => { void (searched ? Promise.resolve() : returnLookUp()).then(resolve) })
    })
    deps.later?.(settled)
  }

  return new Response(stream, {
    status: 200,
    headers: {
      'content-type': 'text/event-stream; charset=utf-8',
      'cache-control': 'no-store, no-transform',
      'connection': 'keep-alive',
      'x-accel-buffering': 'no',
      ...(lookUps ? { [LOOKUPS_HEADER]: lookUps } : {}),
    },
  })
}
