// OpenAI's Responses API is the one where this model can think and call tools in the same request; Chat Completions only
// takes tools with thinking switched off. Its stream has other events, so this turns them into the chat.completion chunks
// that chat-stream.ts cleans and the Mac app reads, released versions included.
import { linkedPages, LOOKUP_EVENT, NOTHING_FOUND, pickSources, webSource, withoutCitations, type Source } from './chat-lookup.ts'

/** `searches` is there when she looked something up: OpenAI bills each one. */
export type ReplyTokens = { prompt_tokens: number; cached_tokens: number; completion_tokens: number; reasoning_tokens: number; searches?: number }

export type ReplyHooks = {
  /** The first word, or the first tool call. Once more for an answer that comes after a look-up. */
  onFirst?: () => void
  /** She is looking something up on the web. Called once. */
  onLookUp?: () => void
  /** Token counts, once the model is done. `completion_tokens` includes the thinking. */
  onUsage?: (tokens: ReplyTokens) => void
  /** The reply ended early. A code such as "rate_limit_exceeded" or "max_output_tokens", never any text. */
  onTrouble?: (code: string) => void
}

type Annotation = { type?: unknown; url?: unknown; title?: unknown }
type Item = {
  type?: unknown
  id?: unknown
  // A call to one of the app's tools.
  call_id?: unknown
  name?: unknown
  arguments?: unknown
  // A web search: what it did, and the pages it looked at.
  action?: { type?: unknown; url?: unknown; sources?: unknown }
  // A message, with the pages it names.
  content?: unknown
}
type Event = {
  type?: unknown
  delta?: unknown
  item?: Item
  annotation?: Annotation
  code?: unknown
  response?: {
    output?: unknown
    usage?: { input_tokens?: unknown; output_tokens?: unknown; input_tokens_details?: { cached_tokens?: unknown }; output_tokens_details?: { reasoning_tokens?: unknown } }
    incomplete_details?: { reason?: unknown } | null
    error?: { code?: unknown } | null
  }
}

const encoder = new TextEncoder()
const event = (body: unknown) => encoder.encode(`data: ${JSON.stringify(body)}\n\n`)
const chunk = (delta: Record<string, unknown>, finish: string | null = null) =>
  event({ object: 'chat.completion.chunk', choices: [{ index: 0, delta, finish_reason: finish }] })
const DONE = encoder.encode('data: [DONE]\n\n')

const number = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? v : 0)
/** One of OpenAI's identifiers, as it may go in a log line: never a message, which could quote the conversation. */
export const logCode = (v: unknown, fallback = '') => (typeof v === 'string' && /^[a-z0-9_.[\]-]{1,60}$/i.test(v) ? v : fallback)

/**
 * `maxText`: the longest reply, in characters. The token limit in the request also has to leave room for the thinking, so it
 * can't hold the words themselves down.
 *
 * Once she has searched the web, her words are kept until they are complete, then sent in one piece without the links the
 * model writes into them, followed by the pages they came from. And from then on no tool call goes out: what she does on the
 * Mac is decided by the user's words, never by a web page.
 */
export function responsesToChat(opts: { maxText: number } & ReplyHooks): TransformStream<Uint8Array, Uint8Array> {
  const decoder = new TextDecoder()
  let buffer = ''
  let said = 0
  let first = true
  let over = false
  const calls = new Set<string>()
  let lookedUp = false
  /** Her answer had gone out before anything showed that she had searched for it: only its pages are still to be added. */
  let told = false
  let held = ''
  const searches = new Set<string>()
  const named: Source[] = []
  const consulted: Source[] = []
  type Out = TransformStreamDefaultController<Uint8Array>

  const begin = () => { if (first) { first = false; opts.onFirst?.() } }

  const lookUp = (out: Out, atTheEnd = false) => {
    if (lookedUp) return
    lookedUp = true
    told = atTheEnd && said > 0
    // "Let me check the weather." wasn't the answer: what they wait for is still to come.
    if (!told) first = true
    opts.onLookUp?.()
    if (!told) out.enqueue(event({ object: LOOKUP_EVENT, state: 'searching' }))
  }

  /** The answer she looked up, then its pages: the ones she names, or else the ones the search read. */
  const tell = (out: Out, whenEmpty: string) => {
    if (!named.length) named.push(...linkedPages(held))
    const answer = withoutCitations(held)
    held = ''
    const text = answer || (told ? '' : whenEmpty)
    if (text) {
      begin()
      out.enqueue(chunk({ content: text, looked_up: true }))
    }
    const sources = answer || told ? pickSources(named.length ? named : consulted) : []
    if (sources.length) out.enqueue(event({ object: LOOKUP_EVENT, state: 'done', sources }))
  }

  const finish = (out: Out, reason: string) => {
    over = true
    if (lookedUp) tell(out, calls.size ? '' : NOTHING_FOUND)
    out.enqueue(chunk({}, reason))
    out.enqueue(DONE)
  }

  const keep = (list: Source[], url: unknown, title?: unknown) => {
    const page = webSource(url, title)
    if (page) list.push(page)
  }

  const cite = (a: Annotation | undefined) => { if (a?.type === 'url_citation') keep(named, a.url, a.title) }

  const call = (item: Item, out: Out) => {
    if (typeof item.name !== 'string' || !item.name) return
    const id = typeof item.call_id === 'string' && item.call_id ? item.call_id : `${item.name}:${calls.size}`
    if (calls.has(id)) return
    if (lookedUp) return opts.onTrouble?.('tool_after_search')
    begin()
    const index = calls.size
    calls.add(id)
    const args = typeof item.arguments === 'string' && item.arguments.trim() ? item.arguments : '{}'
    out.enqueue(chunk({ tool_calls: [{ index, id, type: 'function', function: { name: item.name, arguments: args } }] }))
  }

  const done = (item: Item | undefined, out: Out, atTheEnd = false) => {
    if (item?.type === 'function_call') return call(item, out)
    if (item?.type === 'web_search_call') {
      lookUp(out, atTheEnd)
      // Opening one of the results isn't a search.
      if (item.action?.type === 'search') searches.add(typeof item.id === 'string' ? item.id : `${searches.size}`)
      keep(consulted, item.action?.url)
      if (Array.isArray(item.action?.sources)) for (const s of item.action.sources as Annotation[]) keep(consulted, s?.url, s?.title)
    }
    // (The pages have events of their own, in case those didn't come.)
    if (item?.type === 'message' && Array.isArray(item.content)) {
      for (const part of item.content as { annotations?: unknown }[]) if (Array.isArray(part?.annotations)) for (const a of part.annotations as Annotation[]) cite(a)
    }
  }

  const usage = (e: Event) => {
    const u = e.response?.usage
    if (!u) return
    opts.onUsage?.({
      prompt_tokens: number(u.input_tokens), cached_tokens: number(u.input_tokens_details?.cached_tokens),
      completion_tokens: number(u.output_tokens), reasoning_tokens: number(u.output_tokens_details?.reasoning_tokens),
      ...(lookedUp ? { searches: Math.max(1, searches.size) } : {}),
    })
  }

  const handle = (line: string, out: Out) => {
    if (over || !line.startsWith('data:')) return
    let e: Event
    try {
      e = JSON.parse(line.slice(5)) as Event
    } catch {
      return
    }
    switch (e?.type) {
      case 'response.output_text.delta': {
        if (typeof e.delta !== 'string' || !e.delta) return
        said += e.delta.length
        if (lookedUp) {
          held += e.delta
          out.enqueue(chunk({}))
        } else {
          begin()
          out.enqueue(chunk({ content: e.delta }))
        }
        if (said < opts.maxText) return
        // Long enough for the notch. Ending the stream here stops the model as well.
        opts.onTrouble?.('reply_too_long')
        finish(out, 'length')
        out.terminate()
        return
      }
      case 'response.output_item.added':
        if (e.item?.type === 'web_search_call') return lookUp(out)
        return out.enqueue(chunk({}))
      case 'response.web_search_call.in_progress':
      case 'response.web_search_call.searching':
        lookUp(out)
        return out.enqueue(chunk({}))
      case 'response.output_text.annotation.added':
        return cite(e.annotation)
      case 'response.output_item.done':
        return done(e.item, out)
      case 'response.completed':
      case 'response.incomplete': {
        // (They are all in here too, in case an event of their own didn't come.)
        if (Array.isArray(e.response?.output)) for (const item of e.response.output as Item[]) done(item, out, true)
        usage(e)
        const cut = e.type === 'response.incomplete'
        if (cut) opts.onTrouble?.(logCode(e.response?.incomplete_details?.reason, 'incomplete'))
        return finish(out, cut ? 'length' : calls.size ? 'tool_calls' : 'stop')
      }
      case 'response.failed':
      case 'error':
        // What was said so far stays; with nothing said, the app answers by itself or offers Retry.
        usage(e)
        opts.onTrouble?.(logCode(e.response?.error?.code ?? e.code, 'failed'))
        if (lookedUp) tell(out, '')
        over = true
        out.terminate()
        return
      default:
        // Thinking, a refusal, and everything else the app has no use for: only a sign that the connection is alive.
        out.enqueue(chunk({}))
    }
  }

  return new TransformStream<Uint8Array, Uint8Array>({
    transform(bytes, out) {
      buffer += decoder.decode(bytes, { stream: true })
      const lines = buffer.split(/\r?\n/)
      buffer = lines.pop() ?? ''
      for (const line of lines) handle(line, out)
    },
    flush(out) {
      buffer += decoder.decode()
      if (buffer) handle(buffer, out)
      if (lookedUp && !over) tell(out, '')
    },
  })
}
