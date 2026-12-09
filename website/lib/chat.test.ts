import test from 'node:test'
import assert from 'node:assert/strict'
import { handleChat, type ChatDeps } from './chat-handler.ts'
import {
  CHAT_PER_MINUTE,
  CHAT_SYSTEM_PROMPT,
  CHAT_TOOL_NAMES,
  FREEAI_DEFAULT_MODEL,
  chatModel,
  chatUpstreamBody,
  chatClientKey,
  filterChatTools,
  CHAT_MAX_TOOLS_JSON,
  sseDelta,
} from './chat.ts'
import { CHAT_PER_DAY_BASIC, CHAT_PER_DAY_PRO } from './plan.ts'
import type { Entitlement } from './entitlement.ts'

function sseChunk(text: string): Uint8Array {
  const line = `data: ${JSON.stringify({ choices: [{ delta: { content: text } }] })}\n\n`
  return new TextEncoder().encode(line)
}

function mockUpstream(parts: string[], status = 200): Response {
  const stream = new ReadableStream<Uint8Array>({
    start(c) {
      for (const p of parts) c.enqueue(sseChunk(p))
      c.enqueue(new TextEncoder().encode('data: [DONE]\n\n'))
      c.close()
    },
  })
  return new Response(stream, { status, headers: { 'content-type': 'text/event-stream' } })
}

function deps(over: Partial<ChatDeps> & { limited?: Set<string> } = {}): ChatDeps {
  const hits = over.limited ?? new Set<string>()
  return {
    entitlementFor: over.entitlementFor ?? (async () => ({ ok: true, plan: 'pro' } as Entitlement)),
    rateLimited: over.rateLimited ?? ((bucket, key, max) => {
      const id = `${bucket}:${key}`
      const n = [...hits].filter((h) => h.startsWith(id + '#')).length
      if (n >= max) return true
      hits.add(`${id}#${n}`)
      return false
    }),
    clientIp: over.clientIp ?? (() => '1.2.3.4'),
    fetch: over.fetch ?? (async () => mockUpstream(['Hello. '])),
    env: over.env ?? ({ FREEAI_API_KEY: 'sk-test', FREEAI_MODEL: FREEAI_DEFAULT_MODEL } as Record<string, string | undefined>),
  }
}

function req(body: unknown, headers: Record<string, string> = {}): Request {
  return new Request('http://localhost/api/chat', {
    method: 'POST',
    headers: { 'content-type': 'application/json', ...headers },
    body: JSON.stringify(body),
  })
}

test('chat model defaults to self-hosted Qwen 3.6 35B id qwen7b', () => {
  assert.equal(FREEAI_DEFAULT_MODEL, 'qwen7b')
  assert.equal(chatModel({}), 'qwen7b')
  assert.equal(chatModel({ FREEAI_MODEL: 'qwen3-coder' }), 'qwen3-coder')
  const body = chatUpstreamBody('Hi', 'qwen7b')
  assert.equal(body.stream, true)
  assert.equal(body.messages[0].role, 'system')
  assert.equal(body.messages[0].content, CHAT_SYSTEM_PROMPT)
  assert.ok(CHAT_SYSTEM_PROMPT.includes('1 to 2 short sentences'))
  assert.ok(CHAT_SYSTEM_PROMPT.toLowerCase().includes('no emojis'))
  assert.ok(CHAT_SYSTEM_PROMPT.toLowerCase().includes('no markdown'))
  assert.ok(CHAT_SYSTEM_PROMPT.includes('Misbah Ansari'))
  assert.ok(CHAT_SYSTEM_PROMPT.toLowerCase().includes('call a tool'))
  assert.ok(CHAT_TOOL_NAMES.includes('browser_search'))
})

test('sseDelta reads OpenAI streaming tokens and ignores done', () => {
  assert.equal(sseDelta('data: {"choices":[{"delta":{"content":"Hi"}}]}'), 'Hi')
  assert.equal(sseDelta('data: [DONE]'), '')
  assert.equal(sseDelta(': keep-alive'), '')
  assert.equal(sseDelta('data: not-json'), '')
})

test('missing FREEAI_API_KEY is 503 and does not call free.ai', async () => {
  let called = 0
  const res = await handleChat(req({ prompt: 'Hi' }), deps({
    env: {},
    fetch: async () => { called += 1; return mockUpstream(['x']) },
  }))
  assert.equal(res.status, 503)
  assert.equal(called, 0)
  const body = await res.json() as { error: string }
  assert.equal(body.error, 'chat is not configured')
})

test('licence refusal is 402 and does not call free.ai', async () => {
  let called = 0
  const res = await handleChat(req({ prompt: 'Hi' }), deps({
    entitlementFor: async () => ({ ok: false, status: 402, reason: 'invalid license' }),
    fetch: async () => { called += 1; return mockUpstream(['x']) },
  }))
  assert.equal(res.status, 402)
  assert.equal(called, 0)
})

test('unlicensed chat is 402 plan required', async () => {
  let called = 0
  const res = await handleChat(req({ prompt: 'Hi' }), deps({
    entitlementFor: async () => ({ ok: true, plan: 'none' }),
    fetch: async () => { called += 1; return mockUpstream(['x']) },
  }))
  assert.equal(res.status, 402)
  assert.equal(called, 0)
  const body = await res.json() as { error: string }
  assert.equal(body.error, 'plan required')
})

test('entitlement without a plan is 402', async () => {
  const res = await handleChat(req({ prompt: 'Hi' }), deps({
    entitlementFor: async () => ({ ok: true } as Entitlement),
  }))
  assert.equal(res.status, 402)
  const body = await res.json() as { error: string }
  assert.equal(body.error, 'plan required')
})

test('rate limit per verified install is 429', async () => {
  const limited = new Set<string>()
  const d = deps({ limited, entitlementFor: async () => ({ ok: true, plan: 'pro', instance: 'inst-1' }) })
  const headers = { 'x-heykiki-instance': 'inst-1' }
  for (let i = 0; i < CHAT_PER_MINUTE; i++) {
    const r = await handleChat(req({ prompt: 'Hi' }, headers), d)
    assert.equal(r.status, 200, `call ${i}`)
    await r.body?.cancel()
  }
  const blocked = await handleChat(req({ prompt: 'Hi' }, headers), d)
  assert.equal(blocked.status, 429)
})

test('pro daily cap is 160', async () => {
  const hits: string[] = []
  const d = deps({
    entitlementFor: async () => ({ ok: true, plan: 'pro' }),
    rateLimited: (bucket, key, max) => {
      if (bucket !== 'chat-day') return false
      const n = hits.filter((h) => h === key).length
      if (n >= max) return true
      hits.push(key)
      return false
    },
  })
  for (let i = 0; i < CHAT_PER_DAY_PRO; i++) {
    const r = await handleChat(req({ prompt: 'Hi' }), d)
    assert.equal(r.status, 200)
    await r.body?.cancel()
  }
  const blocked = await handleChat(req({ prompt: 'Hi' }), d)
  assert.equal(blocked.status, 429)
  const body = await blocked.json() as { error: string }
  assert.equal(body.error, 'daily limit')
})

test('basic daily cap is 40', async () => {
  const hits: string[] = []
  const d = deps({
    entitlementFor: async () => ({ ok: true, plan: 'basic' }),
    rateLimited: (bucket, key, max) => {
      if (bucket !== 'chat-day') return false
      const n = hits.filter((h) => h === key).length
      if (n >= max) return true
      hits.push(key)
      return false
    },
  })
  for (let i = 0; i < CHAT_PER_DAY_BASIC; i++) {
    const r = await handleChat(req({ prompt: 'Hi' }), d)
    assert.equal(r.status, 200)
    await r.body?.cancel()
  }
  const blocked = await handleChat(req({ prompt: 'Hi' }), d)
  assert.equal(blocked.status, 429)
  assert.equal(hits.length, CHAT_PER_DAY_BASIC)
})

test('empty prompt is 400', async () => {
  const res = await handleChat(req({ prompt: '  ' }), deps())
  assert.equal(res.status, 400)
})

test('streams tokens from mocked free.ai', async () => {
  const res = await handleChat(req({ prompt: 'What is a monad?' }), deps({
    fetch: async (_url, init) => {
      const body = JSON.parse(String(init?.body)) as { model: string; stream: boolean; messages: unknown[] }
      assert.equal(body.model, 'qwen7b')
      assert.equal(body.stream, true)
      assert.equal(body.messages.length, 2)
      return mockUpstream(['A monad is ', 'a pattern for chaining.'])
    },
  }))
  assert.equal(res.status, 200)
  assert.ok((res.headers.get('content-type') ?? '').includes('text/event-stream'))
  const text = await res.text()
  assert.ok(text.includes('A monad is '))
  assert.ok(text.includes('a pattern for chaining.'))
  assert.equal(sseDelta(text.split('\n').find((l) => l.startsWith('data: {')) ?? ''), 'A monad is ')
})

test('tools array is forwarded; unknown names are dropped', async () => {
  const browser = { type: 'function', function: { name: 'browser_search', parameters: { type: 'object' } } }
  const evil = { type: 'function', function: { name: 'run_shell', parameters: { type: 'object' } } }
  assert.deepEqual(filterChatTools([browser, evil]), [browser])
  assert.equal(filterChatTools([]), undefined)
  assert.equal(filterChatTools(null), undefined)
  let sawTools: unknown
  const res = await handleChat(req({ prompt: 'find courses on YouTube in Brave', tools: [browser, evil] }), deps({
    fetch: async (_url, init) => {
      const body = JSON.parse(String(init?.body)) as { tools?: unknown[]; tool_choice?: string }
      sawTools = body.tools
      assert.equal(body.tool_choice, 'auto')
      const line = `data: ${JSON.stringify({ choices: [{ delta: { tool_calls: [{ index: 0, function: { name: 'browser_search', arguments: '{"query":"x"}' } }] } }] })}\n\n`
      const stream = new ReadableStream<Uint8Array>({
        start(c) {
          c.enqueue(new TextEncoder().encode(line))
          c.enqueue(new TextEncoder().encode('data: [DONE]\n\n'))
          c.close()
        },
      })
      return new Response(stream, { status: 200, headers: { 'content-type': 'text/event-stream' } })
    },
  }))
  assert.equal(res.status, 200)
  assert.deepEqual(sawTools, [browser])
  const text = await res.text()
  assert.ok(text.includes('browser_search'))
  assert.ok(text.includes('tool_calls'))
})

test('no tools in the request means no tools sent upstream', async () => {
  const res = await handleChat(req({ prompt: 'What is a black hole?' }), deps({
    fetch: async (_url, init) => {
      const body = JSON.parse(String(init?.body)) as { tools?: unknown; tool_choice?: unknown }
      assert.equal(body.tools, undefined)
      assert.equal(body.tool_choice, undefined)
      return mockUpstream(['A black hole is dense gravity.'])
    },
  }))
  assert.equal(res.status, 200)
  await res.body?.cancel()
})

test('upstream 429 becomes 429; 500 becomes 502', async () => {
  const tooMany = await handleChat(req({ prompt: 'Hi' }), deps({
    fetch: async () => new Response('nope', { status: 429 }),
  }))
  assert.equal(tooMany.status, 429)
  const boom = await handleChat(req({ prompt: 'Hi' }), deps({
    fetch: async () => new Response('nope', { status: 500 }),
  }))
  assert.equal(boom.status, 502)
  const down = await handleChat(req({ prompt: 'Hi' }), deps({
    fetch: async () => { throw new Error('offline') },
  }))
  assert.equal(down.status, 502)
})

test('unverified x-heykiki-instance is ignored: free requests are counted by IP', async () => {
  const limited = new Set<string>()
  const d = deps({ limited })
  for (let i = 0; i < CHAT_PER_MINUTE; i++) {
    const r = await handleChat(req({ prompt: 'Hi' }, { 'x-heykiki-instance': `made-up-${i}` }), d)
    assert.equal(r.status, 200, `call ${i}`)
    await r.body?.cancel()
  }
  const blocked = await handleChat(req({ prompt: 'Hi' }, { 'x-heykiki-instance': 'yet-another' }), d)
  assert.equal(blocked.status, 429)
})

test('daily cap cannot be dodged by rotating x-heykiki-instance', async () => {
  const keys: string[] = []
  const d = deps({
    rateLimited: (bucket, key, max) => {
      if (bucket !== 'chat-day') return false
      if (keys.filter((k) => k === key).length >= max) return true
      keys.push(key)
      return false
    },
  })
  for (let i = 0; i < CHAT_PER_DAY_PRO; i++) {
    const r = await handleChat(req({ prompt: 'Hi' }, { 'x-heykiki-instance': `spoof-${i}` }), d)
    assert.equal(r.status, 200)
    await r.body?.cancel()
  }
  const blocked = await handleChat(req({ prompt: 'Hi' }, { 'x-heykiki-instance': 'spoof-new' }), d)
  assert.equal(blocked.status, 429)
  assert.equal(new Set(keys).size, 1)
})

test('rate-limit bucket: verified instance, else IP', () => {
  assert.equal(chatClientKey({ ok: true, plan: 'pro', instance: 'lki_9' }, '1.2.3.4'), 'licence:lki_9')
  assert.equal(chatClientKey({ ok: true, plan: 'pro' }, '1.2.3.4'), 'ip:1.2.3.4')
  assert.equal(chatClientKey({ ok: true, plan: 'basic', instance: '' }, '1.2.3.4'), 'ip:1.2.3.4')
})

test('two verified installs behind one IP have separate minute buckets', async () => {
  const limited = new Set<string>()
  const a = deps({ limited, entitlementFor: async () => ({ ok: true, plan: 'pro', instance: 'inst-a' }) })
  const b = deps({ limited, entitlementFor: async () => ({ ok: true, plan: 'pro', instance: 'inst-b' }) })
  for (let i = 0; i < CHAT_PER_MINUTE; i++) {
    const r = await handleChat(req({ prompt: 'Hi' }), a)
    await r.body?.cancel()
  }
  assert.equal((await handleChat(req({ prompt: 'Hi' }), a)).status, 429)
  const ok = await handleChat(req({ prompt: 'Hi' }), b)
  assert.equal(ok.status, 200)
  await ok.body?.cancel()
})

test('tool definitions: one per name, and oversized lists are dropped', () => {
  const browser = { type: 'function', function: { name: 'browser_search', parameters: { type: 'object' } } }
  assert.deepEqual(filterChatTools([browser, browser, browser]), [browser])
  const padded = { type: 'function', function: { name: 'open_url', description: 'x'.repeat(CHAT_MAX_TOOLS_JSON), parameters: { type: 'object' } } }
  assert.equal(filterChatTools([browser, padded]), undefined)
})
