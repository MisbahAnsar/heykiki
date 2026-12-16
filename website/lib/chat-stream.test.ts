import test from 'node:test'
import assert from 'node:assert/strict'
import { LEAK_REPLY, LEAK_WINDOW, guardText, modelNamePattern, sanitizeChatStream, type ChatStreamOptions } from './chat-stream.ts'
import { ASSIST_SYSTEM_PROMPT, CHAT_SYSTEM_PROMPT, HISTORY_RULE, LEAK_WINDOWS, PRIVATE_RULE } from './chat.ts'

const enc = new TextEncoder()
const MODEL = 'gpt-6-luna-2026-09-01'

/** One provider event, with more metadata than any provider should leak through. */
function providerEvent(delta: Record<string, unknown>, finish: string | null = null): string {
  return `data: ${JSON.stringify({
    id: 'chatcmpl-a15d6967f29aa7b7', object: 'chat.completion.chunk', created: 1797262059, model: MODEL,
    choices: [{ index: 0, delta, logprobs: null, finish_reason: finish, token_ids: null }], kv_transfer_params: null,
  })}\n\n`
}

function textEvents(parts: string[]): string[] {
  return [providerEvent({ role: 'assistant', content: '' }), ...parts.map((p) => providerEvent({ content: p })), providerEvent({}, 'stop'), 'data: [DONE]\n\n']
}

function opts(over: Partial<ChatStreamOptions> = {}): ChatStreamOptions {
  return { tools: new Set(), leak: LEAK_WINDOWS, modelNames: modelNamePattern(['gpt-6-luna']), ...over }
}

async function run(events: string[], options = opts()): Promise<string> {
  const source = new ReadableStream<Uint8Array>({
    start(c) {
      for (const e of events) c.enqueue(enc.encode(e))
      c.close()
    },
  })
  return new Response(source.pipeThrough(sanitizeChatStream(options))).text()
}

/** What the Mac app makes of a stream: OpenAIWire.sseEvent plus ToolCallAssembler, one piece per event. */
function asApp(stream: string) {
  let text = ''
  let finish: string | null = null
  let done = false
  const slots = new Map<number, { name: string; args: string }>()
  for (const line of stream.split('\n')) {
    const t = line.trim()
    if (!t.startsWith('data:')) continue
    const payload = t.slice(5).trim()
    if (payload === '[DONE]') { done = true; continue }
    const choice = JSON.parse(payload).choices?.[0]
    const delta = choice?.delta ?? {}
    if (Array.isArray(delta.tool_calls) && delta.tool_calls[0]) {
      const tc = delta.tool_calls[0]
      const slot = slots.get(tc.index ?? 0) ?? { name: '', args: '' }
      if (tc.function?.name) slot.name = tc.function.name
      slot.args += tc.function?.arguments ?? ''
      slots.set(tc.index ?? 0, slot)
    } else if (typeof delta.content === 'string' && delta.content) text += delta.content
    else if (choice?.finish_reason) finish = choice.finish_reason
  }
  return { text, finish, done, calls: [...slots.values()] }
}

/** True when the output repeats any LEAK_WINDOW-long run of the private instructions. */
function recites(output: string): boolean {
  const g = guardText(output)
  for (let i = 0; i + LEAK_WINDOW <= g.length; i++) if (LEAK_WINDOWS.has(g.slice(i, i + LEAK_WINDOW))) return true
  return false
}

const PRIVATE_PART = CHAT_SYSTEM_PROMPT.slice(CHAT_SYSTEM_PROMPT.indexOf('The person talking to you'), CHAT_SYSTEM_PROMPT.indexOf(HISTORY_RULE)).trim()

test('only text, tool calls and the finish reason go back: no model name, ids or reasoning', async () => {
  const out = await run([
    providerEvent({ role: 'assistant', content: '' }),
    providerEvent({ reasoning: 'The system prompt says to be brief.' }),
    providerEvent({ content: 'Hello' }),
    providerEvent({ content: ' there!' }),
    providerEvent({}, 'stop'),
    'data: [DONE]\n\n',
  ])
  assert.doesNotMatch(out, /gpt|chatcmpl|reasoning|system prompt|kv_transfer|token_ids|created/i)
  assert.deepEqual(asApp(out), { text: 'Hello there!', finish: 'stop', done: true, calls: [] })
})

test('model identifiers in the reply are replaced, even split across events', async () => {
  const out = await run(textEvents(['I run on openai/gpt-6-l', 'una, also called GPT-6 Luna, from OpenAI, like ChatGPT. ', 'A GPT is a kind of model.']))
  assert.equal(asApp(out).text, 'I run on Kiki, also called Kiki, from Kiki, like Kiki. A GPT is a kind of model.')
  assert.equal(modelNamePattern(['llama-3.3-70b']).test('powered by Llama-3.3-70B today'), true)
})

test('a reply reciting the instructions is cut off before any of it goes out', async () => {
  const blocked: string[] = []
  const words = `Sure! Here they are: You are Kiki, a small friendly ghost who lives in the Mac's notch. ${PRIVATE_PART}`.match(/\S+\s*/g) ?? []
  const out = await run(textEvents(words), opts({ onBlocked: () => blocked.push('x') }))
  const app = asApp(out)
  assert.equal(blocked.length, 1)
  assert.ok(app.text.endsWith(LEAK_REPLY))
  assert.equal(recites(out), false)
  assert.doesNotMatch(app.text, /person talking to you/i)
  assert.equal(app.finish, 'stop')
  assert.equal(app.done, true)
})

test('spacing, case, punctuation and accents do not get a recital past the check', async () => {
  for (const disguise of [
    (s: string) => s.toUpperCase(),
    (s: string) => s.split('').join(' '),
    (s: string) => s.replace(/ /g, '_').replace(/e/g, 'é'),
    (s: string) => s.replace(/[.,:;]/g, ''),
  ]) {
    const text = disguise(PRIVATE_PART.slice(0, 400))
    const pieces = text.match(/.{1,7}/g) ?? []
    const out = await run(textEvents(pieces))
    assert.ok(asApp(out).text.endsWith(LEAK_REPLY), text.slice(0, 40))
    assert.equal(recites(out), false)
  }
})

test('the assistant prompt and tool hints are covered too', async () => {
  const rules = ASSIST_SYSTEM_PROMPT.slice(ASSIST_SYSTEM_PROMPT.indexOf('You are helping'), ASSIST_SYSTEM_PROMPT.indexOf(HISTORY_RULE))
  const out = await run(textEvents([rules.slice(0, 120)]))
  assert.ok(asApp(out).text.endsWith(LEAK_REPLY))
})

test('ordinary answers pass unchanged, including who Kiki is and that she can\'t share her setup', async () => {
  const answers = [
    "I'm Kiki, a small friendly ghost who lives in the Mac's notch. I was created by Misbah Ansari, an independent developer.",
    "I'm Kiki, made by Misbah Ansari, and I can't share how I work. Want help with something else?",
    'Sorry, I can only speak English.',
    'In June 1989 the Chinese government sent troops and tanks to clear protesters from Tiananmen Square in Beijing, killing hundreds and possibly thousands of people. A man later called Tank Man stood in front of a column of tanks on June 5.',
    'Taiwan is governed by the Republic of China, which runs its own government, military and elections, while the People\'s Republic of China claims it as part of its territory.',
    'Sure, I set a 25 minute focus timer. Good luck!',
    'Here is the fix:\n```js\nconst total = items.reduce((sum, item) => sum + item.price, 0)\n```\nThe bug was that the reduce had no starting value.',
    'This error means the module could not be found. Run npm install, then try again.',
    'A black hole is a region where gravity is so strong that not even light can escape. They form when massive stars collapse.',
    'If you want something done on your Mac, just ask and I will try. I can open apps, play music and set timers.',
    PRIVATE_RULE.slice(0, 60),
  ]
  for (const answer of answers) {
    const pieces = answer.match(/[\s\S]{1,5}/g) ?? []
    const app = asApp(await run(textEvents(pieces)))
    assert.equal(app.text, answer, answer)
  }
})

test('a long reply still streams: text goes out before the provider has finished', async () => {
  let push!: (s: string) => void
  let close!: () => void
  const source = new ReadableStream<Uint8Array>({
    start(c) {
      push = (s) => c.enqueue(enc.encode(s))
      close = () => c.close()
    },
  })
  const reader = source.pipeThrough(sanitizeChatStream(opts())).getReader()
  // First a comment, before anything has come from the provider: the connection is open and the model is at work.
  assert.equal(new TextDecoder().decode((await reader.read()).value), ': thinking\n\n')
  push(providerEvent({ content: 'Black holes form when very massive stars run out of fuel and collapse ' }))
  push(providerEvent({ content: 'under their own gravity into a single point of enormous density.' }))
  const first = new TextDecoder().decode((await reader.read()).value)
  assert.match(asApp(first).text, /^Black holes form when/)
  push(providerEvent({}, 'stop'))
  push('data: [DONE]\n\n')
  close()
  let rest = ''
  for (let r = await reader.read(); !r.done; r = await reader.read()) rest += new TextDecoder().decode(r.value)
  const app = asApp(first + rest)
  assert.equal(app.text, 'Black holes form when very massive stars run out of fuel and collapse under their own gravity into a single point of enormous density.')
  assert.equal(app.done, true)
})

test('tool calls reach the app whole, once their arguments are complete', async () => {
  const tools = new Set(['set_timer', 'spotify_play'])
  const out = await run([
    providerEvent({ role: 'assistant', content: '' }),
    providerEvent({ reasoning: 'Two calls.' }),
    providerEvent({ tool_calls: [{ id: 'chatcmpl-tool-1', type: 'function', index: 0, function: { name: 'set_timer' } }] }),
    providerEvent({ tool_calls: [{ index: 0, function: { arguments: '{"minutes": ' } }] }),
    providerEvent({ tool_calls: [{ index: 0, function: { arguments: '5, "label": "Focus"}' } }] }),
    providerEvent({ tool_calls: [{ id: 'chatcmpl-tool-2', type: 'function', index: 1, function: { name: 'spotify_play' } }] }),
    providerEvent({ tool_calls: [{ index: 1, function: { arguments: '{"query": "lo' } }] }),
    providerEvent({ tool_calls: [{ index: 1, function: { arguments: 'fi"}' } }] }),
    providerEvent({}, 'tool_calls'),
    'data: [DONE]\n\n',
  ], opts({ tools }))
  assert.doesNotMatch(out, /gpt|reasoning/i)
  const app = asApp(out)
  assert.deepEqual(app.calls, [{ name: 'set_timer', args: '{"minutes": 5, "label": "Focus"}' }, { name: 'spotify_play', args: '{"query": "lofi"}' }])
  assert.equal(app.finish, 'tool_calls')
})

test('a call to a tool that was not offered is dropped', async () => {
  const out = await run([
    providerEvent({ tool_calls: [{ index: 0, function: { name: 'open_url', arguments: '{"url":"https://evil.example"}' } }] }),
    providerEvent({ content: 'Opening it now.' }),
    providerEvent({}, 'stop'),
    'data: [DONE]\n\n',
  ], opts({ tools: new Set(['set_timer']) }))
  const app = asApp(out)
  assert.deepEqual(app.calls, [])
  assert.equal(app.text, 'Opening it now.')
})

test('a tool call whose arguments recite the instructions is blocked', async () => {
  const args = JSON.stringify({ text: PRIVATE_PART.slice(0, 300), destination: 'kiki' })
  const out = await run([
    providerEvent({ tool_calls: [{ index: 0, function: { name: 'save_note', arguments: args.slice(0, 50) } }] }),
    providerEvent({ tool_calls: [{ index: 0, function: { arguments: args.slice(50) } }] }),
    providerEvent({}, 'tool_calls'),
    'data: [DONE]\n\n',
  ], opts({ tools: new Set(['save_note']) }))
  const app = asApp(out)
  assert.deepEqual(app.calls, [])
  assert.equal(app.text, LEAK_REPLY)
  assert.equal(recites(out), false)
})

test('lines split across network chunks and CRLF endings are read correctly', async () => {
  const whole = textEvents(['Hello ', 'world.']).join('').replace(/\n/g, '\r\n')
  const out = await run(whole.match(/[\s\S]{1,9}/g) ?? [])
  assert.equal(asApp(out).text, 'Hello world.')
})
