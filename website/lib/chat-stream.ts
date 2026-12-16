// The reply stream /api/chat sends back to the app. It is rebuilt event by event from the model provider's stream and
// carries only what the app reads: text, tool calls and the finish reason, in OpenAI's chat.completion.chunk shape, and for
// something she looked up that she is searching and then the pages (chat-lookup.ts).
// Everything else the provider sends (its model name, ids, reasoning, token ids, usage) is dropped, model identifiers in
// the text are replaced, and a reply that starts reciting Kiki's instructions is cut off before any of them goes out.
import { LOOKUP_EVENT, pickSources, webSource, type Source } from './chat-lookup.ts'

/** How many letters and digits in a row must match the instructions for a reply to count as reciting them. */
export const LEAK_WINDOW = 32
/** What Kiki says instead when a reply was cut off for reciting her instructions. */
export const LEAK_REPLY = "Sorry, I can't share how I'm set up, but I'm happy to help with something else."
const KEEP_ALIVE_MS = 5_000

/** Lower-case letters and digits only, so spacing, punctuation, case and accents can't hide a match. */
export function guardText(text: string): string {
  return text.normalize('NFKD').toLowerCase().replace(/[^a-z0-9]/g, '')
}

/** Every LEAK_WINDOW-long run of the given texts (the parts of the instructions that are not meant to be said). */
export function leakWindows(texts: readonly string[], size = LEAK_WINDOW): Set<string> {
  const out = new Set<string>()
  for (const t of texts) {
    const g = guardText(t)
    for (let i = 0; i + size <= g.length; i++) out.add(g.slice(i, i + size))
  }
  return out
}

function escapeRegExp(s: string) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

// The model, product and company behind Kiki, however the reply spaces or hyphenates them ("gpt-6-luna",
// "GPT-6 Luna", "ChatGPT", "OpenAI"). Models often write a non-breaking hyphen, hence the dash list.
const DASH = String.raw`[-\u2010-\u2015_\s]`
const KNOWN_NAMES = [
  String.raw`\b(?:openai\/)?gpt${DASH}?6(?:\.\d+)?(?:${DASH}(?:luna|sol|astra|terra))?(?:${DASH}\d{4}-\d{2}-\d{2})?\b`,
  String.raw`\bchat${DASH}?gpt(?:${DASH}?\d+(?:\.\d+)?)?\b`,
  String.raw`\bopen-?ai\b`,
]

/** The names a reply must not use for Kiki's model, plus the configured model ids. */
export function modelNamePattern(extra: readonly string[] = []): RegExp {
  const names = [...new Set(extra.map((s) => s.trim()).filter((s) => s.length >= 4))]
    .sort((a, b) => b.length - a.length)
    .map((s) => `${/^\w/.test(s) ? '\\b' : ''}${escapeRegExp(s)}${/\w$/.test(s) ? '\\b' : ''}`)
  // The general patterns go first: they also take a dated or vendor-prefixed id whole.
  return new RegExp([...KNOWN_NAMES, ...names].join('|'), 'gi')
}

/**
 * An answer from the web may well be about the company behind her ("OpenAI released …"), so there only a sentence about
 * herself has the name replaced: "Kiki released …" would be false.
 */
const HERSELF = /\b(i(['’]m| am| was| run| use| work)|me|my|myself|(hey ?)?kiki)\b/i
const SENTENCE = /[\s\S]+?(?:[.!?]+(?=\s|$)\s*|$)/g

export type ChatStreamOptions = {
  /** Tool names offered in this request; a call to any other tool is dropped. */
  tools: ReadonlySet<string>
  /** From leakWindows(). */
  leak: ReadonlySet<string>
  /** From modelNamePattern(). */
  modelNames: RegExp
  /** Called once when a reply was cut off (for a log line; never with the text). */
  onBlocked?: () => void
}

type Slot = { id?: string; name: string; args: string; sent: boolean }

const encoder = new TextEncoder()
const event = (body: unknown) => encoder.encode(`data: ${JSON.stringify(body)}\n\n`)
const chunk = (delta: Record<string, unknown>, finish: string | null = null) =>
  event({ object: 'chat.completion.chunk', choices: [{ index: 0, delta, finish_reason: finish }] })

function jsonObject(text: string): boolean {
  try {
    const v = JSON.parse(text) as unknown
    return v !== null && typeof v === 'object' && !Array.isArray(v)
  } catch {
    return false
  }
}

/** Turns the provider's event stream into the one the app gets (see the top of this file). */
export function sanitizeChatStream(opts: ChatStreamOptions): TransformStream<Uint8Array, Uint8Array> {
  const decoder = new TextDecoder()
  let buffer = ''
  let pending = ''
  let seen = ''
  let sentText = false
  let finished = false
  let lastWrite = Date.now()
  const slots = new Map<number, Slot>()
  let out!: TransformStreamDefaultController<Uint8Array>

  const write = (bytes: Uint8Array) => {
    lastWrite = Date.now()
    out.enqueue(bytes)
  }
  const scrub = (text: string) => text.replace(opts.modelNames, 'Kiki')

  const recites = (fresh: string, before: string): boolean => {
    const all = before + fresh
    for (let i = Math.max(0, before.length - LEAK_WINDOW + 1); i + LEAK_WINDOW <= all.length; i++) {
      if (opts.leak.has(all.slice(i, i + LEAK_WINDOW))) return true
    }
    return false
  }

  const sendText = (text: string) => {
    if (!text) return
    write(chunk({ content: scrub(text) }))
    sentText = true
  }

  /** Sends what can no longer turn into a recital: all but the last LEAK_WINDOW - 1 letters, cut at a space. */
  const release = (all: boolean) => {
    if (all) {
      sendText(pending)
      pending = ''
      return
    }
    let held = 0
    let cut = -1
    for (let i = pending.length - 1; i >= 0; i--) {
      held += guardText(pending[i]).length
      if (held >= LEAK_WINDOW - 1) { cut = i; break }
    }
    while (cut > 0 && !/\s/.test(pending[cut - 1])) cut--
    // Never cut inside a name ("GPT-6 | Luna"): each half would get past the replacement.
    for (const m of pending.matchAll(opts.modelNames)) if (m.index < cut && m.index + m[0].length > cut) cut = m.index
    if (cut <= 0) return
    sendText(pending.slice(0, cut))
    pending = pending.slice(cut)
  }

  const block = () => {
    finished = true
    pending = ''
    slots.clear()
    opts.onBlocked?.()
    write(chunk({ content: (sentText ? ' ' : '') + LEAK_REPLY }))
    write(chunk({}, 'stop'))
    write(encoder.encode('data: [DONE]\n\n'))
    out.terminate()
  }

  const addText = (text: string) => {
    const fresh = guardText(text)
    if (recites(fresh, seen)) return block()
    seen += fresh
    pending += text
    release(false)
  }

  /** The answer she looked up comes whole, so there is nothing to hold back. */
  const addAnswer = (text: string) => {
    const fresh = guardText(text)
    if (recites(fresh, seen)) return block()
    seen += fresh
    release(true)
    const words = text.replace(SENTENCE, (s) => (HERSELF.test(s) ? scrub(s) : s))
    write(chunk({ content: (sentText ? ' ' : '') + words }))
    sentText = true
  }

  const lookUp = (message: { state?: unknown; sources?: unknown }) => {
    if (message.state === 'searching') {
      // "Let me check the weather." was only for the wait: the app says that she is looking.
      if (!sentText) pending = ''
      write(event({ object: LOOKUP_EVENT, state: 'searching' }))
    } else if (message.state === 'done' && Array.isArray(message.sources)) {
      release(true)
      const pages = (message.sources as Partial<Source>[]).flatMap((s) => webSource(s?.url, s?.title) ?? [])
      if (pages.length) write(event({ object: LOOKUP_EVENT, state: 'done', sources: pickSources(pages) }))
    }
  }

  const sendTool = (index: number, slot: Slot) => {
    slot.sent = true
    if (!opts.tools.has(slot.name)) return
    if (recites(guardText(slot.args), '')) return block()
    release(true)
    write(chunk({ tool_calls: [{ index, ...(slot.id ? { id: slot.id } : {}), type: 'function', function: { name: slot.name, arguments: slot.args } }] }))
  }

  const addTool = (raw: unknown) => {
    const tc = (raw ?? {}) as { index?: unknown; id?: unknown; function?: { name?: unknown; arguments?: unknown } }
    const index = typeof tc.index === 'number' ? tc.index : 0
    const slot = slots.get(index) ?? { name: '', args: '', sent: false }
    if (typeof tc.id === 'string' && tc.id) slot.id = tc.id
    if (typeof tc.function?.name === 'string' && tc.function.name) slot.name = tc.function.name
    if (typeof tc.function?.arguments === 'string') slot.args += tc.function.arguments
    slots.set(index, slot)
    // The app runs a call as soon as its arguments are complete JSON, so it goes out then, whole.
    if (!slot.sent && slot.name && jsonObject(slot.args)) sendTool(index, slot)
  }

  const flushAll = () => {
    for (const [index, slot] of [...slots.entries()].sort((a, b) => a[0] - b[0])) {
      if (finished) return
      if (!slot.sent && slot.name) sendTool(index, slot)
    }
    if (!finished) release(true)
  }

  const handle = (line: string) => {
    if (finished) return
    const t = line.trim()
    if (!t.startsWith('data:')) return
    const payload = t.slice(5).trim()
    if (payload === '[DONE]') {
      flushAll()
      if (finished) return
      finished = true
      write(encoder.encode('data: [DONE]\n\n'))
      return
    }
    let message: {
      object?: unknown
      choices?: { delta?: { content?: unknown; tool_calls?: unknown; looked_up?: unknown }; finish_reason?: unknown }[]
      state?: unknown
      sources?: unknown
    } | null
    try {
      message = JSON.parse(payload) as typeof message
    } catch {
      return
    }
    if (message?.object === LOOKUP_EVENT) return lookUp(message)
    const choice = message?.choices?.[0]
    if (!choice) return
    const before = lastWrite
    const content = choice.delta?.content
    if (typeof content === 'string' && content) (choice.delta?.looked_up === true ? addAnswer : addText)(content)
    if (Array.isArray(choice.delta?.tool_calls)) for (const tc of choice.delta.tool_calls) if (!finished) addTool(tc)
    if (finished) return
    if (typeof choice.finish_reason === 'string' && choice.finish_reason) {
      flushAll()
      if (!finished) write(chunk({}, choice.finish_reason))
      return
    }
    // Reasoning and other dropped events still show the app the connection is alive.
    if (lastWrite === before && Date.now() - lastWrite >= KEEP_ALIVE_MS) write(encoder.encode(': keep-alive\n\n'))
  }

  return new TransformStream<Uint8Array, Uint8Array>({
    start(controller) {
      out = controller
      // The response only starts once there is something in it. The app waits longer for an answer once it has.
      write(encoder.encode(': thinking\n\n'))
    },
    transform(bytes) {
      buffer += decoder.decode(bytes, { stream: true })
      const lines = buffer.split(/\r?\n/)
      buffer = lines.pop() ?? ''
      for (const line of lines) handle(line)
    },
    flush() {
      buffer += decoder.decode()
      if (buffer) handle(buffer)
      if (!finished) flushAll()
    },
  })
}
