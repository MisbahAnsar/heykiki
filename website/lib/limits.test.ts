import test from 'node:test'
import assert from 'node:assert/strict'
import { DEFAULT_LIMITS, limitsFor, limitTier } from './limits.ts'
import { handleChat, type ChatDeps } from './chat-handler.ts'
import { handleSpeak, type SpeakDeps } from './speak-handler.ts'
import { handleUsage } from './usage-handler.ts'
import { memoryUsageStore, type UsageStore } from './usage/store.ts'
import { ipSubject, sha256, usageSubject } from './usage/meter.ts'
import { CHAT_MAX_IMAGE_CHARS, FREEAI_CHAT_URL, ASSIST_SYSTEM_PROMPT, visionTargets } from './chat.ts'
import type { Entitlement } from './entitlement.ts'
import { CHAT_TOOL_CATALOG } from './chat-tools.ts'

const KEY = 'lk_made_up_key_for_tests'
const IMAGE = `data:image/jpeg;base64,${'A'.repeat(1000)}`

const who = {
  basic: { ok: true, plan: 'basic', instance: 'i-basic', keyHash: sha256(`${KEY}-basic`) },
  pro: { ok: true, plan: 'pro', instance: 'i-pro', keyHash: sha256(`${KEY}-pro`) },
  trial: { ok: true, plan: 'pro', trial: true, instance: 'i-trial', keyHash: sha256(`${KEY}-trial`) },
} satisfies Record<string, Entitlement>

/** A clock tests can move, shared by the store and the handlers. */
function clock(start = '2026-12-13T10:00:00Z') {
  let t = new Date(start).getTime()
  return { now: () => new Date(t), ms: () => t, advance: (ms: number) => { t += ms } }
}

const sse = () => new Response('data: [DONE]\n\n', { status: 200, headers: { 'content-type': 'text/event-stream' } })

function world(tier: keyof typeof who, env: Record<string, string> = {}) {
  const time = clock()
  const store: UsageStore = memoryUsageStore(time.ms)
  const sent: { url: string; auth: string; body: any }[] = []
  const chat: ChatDeps = {
    entitlementFor: async () => who[tier],
    clientIp: () => '1.2.3.4',
    fetch: (async (url: string, init?: RequestInit) => {
      sent.push({ url, auth: String((init?.headers as Record<string, string>).Authorization ?? ''), body: JSON.parse(String(init?.body)) })
      return sse()
    }) as typeof fetch,
    env: { FREEAI_API_KEY: 'free-test-key', CARTESIA_API_KEY: 'c', CARTESIA_VOICE_ID: 'v', ...env },
    usage: store,
    now: time.now,
  }
  const speak: SpeakDeps = {
    ...chat,
    rateLimited: () => false,
    fetch: (async () => new Response(new Uint8Array([1, 2, 3]), { status: 200 })) as typeof fetch,
  }
  return { time, store, chat, speak, sent }
}

const chatReq = (body: unknown, headers: Record<string, string> = {}) =>
  new Request('http://localhost/api/chat', { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify(body) })

const speakReq = (text: string, headers: Record<string, string> = { 'x-heykiki-license': KEY }) =>
  new Request('http://localhost/api/speak', { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify({ text }) })

/** Sends `n` requests, moving past the burst window after each so only the day and month caps count. */
async function send(w: ReturnType<typeof world>, n: number, body: unknown) {
  for (let i = 0; i < n; i++) {
    const res = await handleChat(chatReq(body), w.chat)
    assert.equal(res.status, 200, `request ${i + 1}`)
    await res.body?.cancel()
    w.time.advance(5_000)
  }
}

test('default limits', () => {
  assert.deepEqual(DEFAULT_LIMITS.basic, { chat: { day: 60, month: 1000 }, vision: { day: 15, month: 200 }, voice: { day: 0, month: 0 } })
  assert.deepEqual(DEFAULT_LIMITS.pro, { chat: { day: 200, month: 3000 }, vision: { day: 50, month: 600 }, voice: { day: 15_000, month: 150_000 } })
  assert.equal(DEFAULT_LIMITS.trial.chat.day, 60)
  assert.equal(DEFAULT_LIMITS.trial.vision.day, 20)
  assert.equal(DEFAULT_LIMITS.trial.voice.day, 6_000)
  assert.equal(limitTier('pro', true), 'trial')
  assert.equal(limitTier('basic', false), 'basic')
  assert.equal(limitTier('none', false), null)
})

test('env vars override limits; Basic voice stays off', () => {
  const env = { LIMIT_PRO_CHAT_DAY: '5', LIMIT_BASIC_VOICE_DAY: '900', LIMIT_TRIAL_VISION_MONTH: 'junk' }
  assert.equal(limitsFor('pro', env).chat.day, 5)
  assert.equal(limitsFor('basic', env).voice.day, 0)
  assert.equal(limitsFor('trial', env).vision.month, DEFAULT_LIMITS.trial.vision.month)
})

for (const tier of ['basic', 'pro', 'trial'] as const) {
  const caps = DEFAULT_LIMITS[tier]

  test(`${tier}: ${caps.chat.day} chats a day, then 429, and midnight resets`, async () => {
    const w = world(tier)
    await send(w, caps.chat.day, { prompt: 'Hi' })
    const res = await handleChat(chatReq({ prompt: 'Hi' }), w.chat)
    assert.equal(res.status, 429)
    const body = await res.json() as Record<string, unknown>
    assert.equal(body.code, 'limit_reached')
    assert.equal(body.bucket, 'chat')
    assert.equal(body.period, 'day')
    assert.equal(body.plan, tier)
    assert.equal(body.remaining, 0)
    assert.equal(body.resetAt, '2026-12-14T00:00:00.000Z')
    assert.equal(typeof body.error, 'string')
    w.time.advance(24 * 3600 * 1000)
    await send(w, 1, { prompt: 'Hi' })
  })

  test(`${tier}: ${caps.vision.day} screen questions a day, counted apart from chat`, async () => {
    const w = world(tier)
    await send(w, caps.vision.day, { prompt: 'What is this?', image: IMAGE })
    const res = await handleChat(chatReq({ prompt: 'What is this?', image: IMAGE }), w.chat)
    assert.equal(res.status, 429)
    assert.equal(((await res.json()) as { bucket: string }).bucket, 'vision')
    await send(w, 1, { prompt: 'Text still works' })
  })
}

test('monthly cap blocks until the next month', async () => {
  const w = world('basic', { LIMIT_BASIC_CHAT_MONTH: '3' })
  await send(w, 3, { prompt: 'Hi' })
  const res = await handleChat(chatReq({ prompt: 'Hi' }), w.chat)
  assert.equal(res.status, 429)
  const body = await res.json() as { period: string; resetAt: string; error: string }
  assert.equal(body.period, 'month')
  assert.equal(body.resetAt, '2027-01-01T00:00:00.000Z')
  assert.match(body.error, /Monthly/)
})

test('burst: the 13th request within a minute is refused', async () => {
  const w = world('pro')
  for (let i = 0; i < 12; i++) await (await handleChat(chatReq({ prompt: 'Hi' }), w.chat)).body?.cancel()
  const res = await handleChat(chatReq({ prompt: 'Hi' }), w.chat)
  assert.equal(res.status, 429)
  assert.equal(((await res.json()) as { bucket: string }).bucket, 'burst')
  w.time.advance(61_000)
  await send(w, 1, { prompt: 'Hi' })
})

test('oversized image is 413 and costs nothing', async () => {
  const w = world('basic')
  const big = `data:image/jpeg;base64,${'A'.repeat(CHAT_MAX_IMAGE_CHARS)}`
  const res = await handleChat(chatReq({ prompt: 'Hi', image: big }), w.chat)
  assert.equal(res.status, 413)
  assert.equal(w.sent.length, 0)
  const bad = await handleChat(chatReq({ prompt: 'Hi', image: 'https://example.com/a.png' }), w.chat)
  assert.equal(bad.status, 400)
  const huge = await handleChat(chatReq({ prompt: 'Hi' }, { 'content-length': '2000000' }), w.chat)
  assert.equal(huge.status, 413)
  await send(w, DEFAULT_LIMITS.basic.vision.day, { prompt: 'What is this?', image: IMAGE })
})

test('a failed upstream call is not counted', async () => {
  const w = world('basic', { LIMIT_BASIC_VISION_DAY: '1' })
  const ok = w.chat.fetch
  w.chat.fetch = (async () => new Response('no', { status: 500 })) as typeof fetch
  assert.equal((await handleChat(chatReq({ prompt: 'What is this?', image: IMAGE }), w.chat)).status, 502)
  w.chat.fetch = ok
  await send(w, 1, { prompt: 'What is this?', image: IMAGE })
})

test('screen request: vision model, image part, context, capped reply, no tools', async () => {
  const w = world('pro')
  const tool = { type: 'function', function: { name: 'open_url', parameters: { type: 'object' } } }
  const context = { app: 'Safari', window: 'Invoice', selection: 'total due', extra: 'dropped' }
  await (await handleChat(chatReq({ prompt: 'explain this', image: IMAGE, context, tools: [tool] }), w.chat)).body?.cancel()
  const [{ url, body }] = w.sent
  assert.equal(url, FREEAI_CHAT_URL)
  assert.equal(body.model, 'qwen-vl')
  assert.equal(body.max_tokens, 500)
  assert.equal(body.tools, undefined)
  assert.equal(body.messages[0].content, ASSIST_SYSTEM_PROMPT)
  assert.equal(body.messages[1].content[1].image_url.url, IMAGE)
  const text = body.messages[1].content[0].text as string
  assert.match(text, /App: Safari/)
  assert.match(text, /total due/)
  assert.match(text, /explain this$/)
  assert.doesNotMatch(text, /dropped/)
})

test('an app from before screen vision works as before', async () => {
  const w = world('pro')
  const tool = { type: 'function', function: { name: 'open_url', parameters: { type: 'object' } } }
  await (await handleChat(chatReq({ prompt: 'open example.com', tools: [tool] }), w.chat)).body?.cancel()
  const [{ body }] = w.sent
  assert.equal(body.messages[1].content, 'open example.com')
  assert.equal(body.max_tokens, 400)
  assert.deepEqual(body.tools, CHAT_TOOL_CATALOG.filter((t) => t.function.name === 'open_url'))
})

test('vision model and fallback provider come from the environment', async () => {
  assert.equal(visionTargets({ FREEAI_API_KEY: 'f', FREE_AI_VISION_MODEL: 'qwen25-vl' })[0].model, 'qwen25-vl')
  assert.equal(visionTargets({ FREEAI_API_KEY: 'f', VISION_MODEL: 'qwen25-vl' })[0].model, 'qwen25-vl')
  const two = visionTargets({ FREEAI_API_KEY: 'f', VISION_API_URL: 'https://vision.example/v1/chat/completions', VISION_API_KEY: 'o', VISION_MODEL: 'big-eyes' })
  assert.deepEqual(two.map((t) => [t.model, t.key]), [['qwen-vl', 'f'], ['big-eyes', 'o']])
  assert.equal(visionTargets({ FREEAI_API_KEY: 'f', VISION_API_URL: 'http://plain.example', VISION_API_KEY: 'o' }).length, 1)

  const w = world('pro', { VISION_API_URL: 'https://vision.example/v1/chat/completions', VISION_API_KEY: 'other-key', VISION_MODEL: 'big-eyes' })
  const calls: string[] = []
  w.chat.fetch = (async (url: string, init?: RequestInit) => {
    calls.push(`${url} ${(init?.headers as Record<string, string>).Authorization}`)
    return url === FREEAI_CHAT_URL ? new Response('down', { status: 503 }) : sse()
  }) as typeof fetch
  const res = await handleChat(chatReq({ prompt: 'What is this?', image: IMAGE }), w.chat)
  assert.equal(res.status, 200)
  assert.deepEqual(calls, [`${FREEAI_CHAT_URL} Bearer free-test-key`, 'https://vision.example/v1/chat/completions Bearer other-key'])
})

test('Pro voice: 15,000 characters a day', async () => {
  const w = world('pro')
  for (let i = 0; i < 25; i++) {
    const res = await handleSpeak(speakReq('a'.repeat(600)), w.speak)
    assert.equal(res.status, 200, `reply ${i + 1}`)
    await res.body?.cancel()
    w.time.advance(5_000)
  }
  const res = await handleSpeak(speakReq('a'), w.speak)
  assert.equal(res.status, 429)
  const body = await res.json() as Record<string, unknown>
  assert.equal(body.code, 'limit_reached')
  assert.equal(body.bucket, 'voice')
  assert.equal(body.remaining, 0)
})

test('trial voice: 6,000 characters a day', async () => {
  const w = world('trial')
  for (let i = 0; i < 10; i++) {
    await (await handleSpeak(speakReq('a'.repeat(600)), w.speak)).body?.cancel()
    w.time.advance(5_000)
  }
  assert.equal((await handleSpeak(speakReq('a'), w.speak)).status, 429)
})

test('Basic voice is still 402, and a failed voice call is not counted', async () => {
  assert.equal((await handleSpeak(speakReq('hello'), world('basic').speak)).status, 402)
  const w = world('pro', { LIMIT_PRO_VOICE_DAY: '10' })
  const ok = w.speak.fetch
  w.speak.fetch = (async () => new Response('no', { status: 500 })) as typeof fetch
  assert.equal((await handleSpeak(speakReq('0123456789'), w.speak)).status, 502)
  w.speak.fetch = ok
  assert.equal((await handleSpeak(speakReq('0123456789'), w.speak)).status, 200)
})

const INTRO = "Hi there! I'm Kiki. I live in your notch. I'll keep an eye on your day and tell you what matters. Hold control and space whenever you want to talk to me, and let go when you are done."
const NAMED_INTRO = INTRO.replace('Hi there!', 'Hi Misbah!')

test('unlicensed previews are capped per address', async () => {
  const w = world('basic', { LIMIT_PREVIEW_VOICE_DAY: String(INTRO.length) })
  w.speak.entitlementFor = async () => ({ ok: true, plan: 'none' })
  assert.equal((await handleSpeak(speakReq(INTRO, {}), w.speak)).status, 200)
  assert.equal((await handleSpeak(speakReq(INTRO, {}), w.speak)).status, 429)
})

test('without a voice licence only Kiki\'s introduction is spoken (the Hear Kiki preview)', async () => {
  const w = world('basic')
  let calls = 0
  w.speak.fetch = (async () => { calls += 1; return new Response(new Uint8Array([1, 2, 3]), { status: 200 }) }) as typeof fetch
  w.speak.entitlementFor = async () => ({ ok: true, plan: 'none' })
  assert.equal((await handleSpeak(speakReq('Say anything I like, for free.', {}), w.speak)).status, 402)
  assert.equal((await handleSpeak(speakReq(INTRO.replace('notch', 'menu bar'), {}), w.speak)).status, 402)
  assert.equal(calls, 0)
  assert.equal((await handleSpeak(speakReq(INTRO, {}), w.speak)).status, 200)
  assert.equal((await handleSpeak(speakReq(NAMED_INTRO, {}), w.speak)).status, 200)
  // A Basic licence may preview the voice too, and nothing else.
  w.speak.entitlementFor = async () => who.basic
  assert.equal((await handleSpeak(speakReq(NAMED_INTRO), w.speak)).status, 200)
  assert.equal((await handleSpeak(speakReq('hello'), w.speak)).status, 402)
  assert.equal(calls, 3)
})

test('ALLOW_UNLICENSED_VOICE: 0 turns previews off, any lets old apps speak freely (still capped)', async () => {
  const off = world('basic', { ALLOW_UNLICENSED_VOICE: '0' })
  off.speak.entitlementFor = async () => ({ ok: true, plan: 'none' })
  assert.equal((await handleSpeak(speakReq(INTRO, {}), off.speak)).status, 402)
  const any = world('basic', { ALLOW_UNLICENSED_VOICE: 'any', LIMIT_PREVIEW_VOICE_DAY: '20' })
  any.speak.entitlementFor = async () => ({ ok: true, plan: 'none' })
  assert.equal((await handleSpeak(speakReq('Your timer is done.', {}), any.speak)).status, 200)
  assert.equal((await handleSpeak(speakReq('Your timer is done.', {}), any.speak)).status, 429)
})

test('all previews together stop at the daily ceiling, whatever the address', async () => {
  const w = world('basic', { LIMIT_PREVIEW_VOICE_GLOBAL_DAY: String(INTRO.length * 2) })
  w.speak.entitlementFor = async () => ({ ok: true, plan: 'none' })
  for (const ip of ['1.1.1.1', '2.2.2.2']) {
    w.speak.clientIp = () => ip
    assert.equal((await handleSpeak(speakReq(INTRO, {}), w.speak)).status, 200, ip)
  }
  w.speak.clientIp = () => '3.3.3.3'
  const res = await handleSpeak(speakReq(INTRO, {}), w.speak)
  assert.equal(res.status, 429)
  assert.equal((await res.json() as { code: string }).code, 'limit_reached')
})

test('voice text has credentials and codes removed before it goes to the voice provider', async () => {
  const w = world('pro')
  let transcript = ''
  w.speak.fetch = (async (_url: string, init?: RequestInit) => {
    transcript = JSON.parse(String(init?.body)).transcript
    return new Response(new Uint8Array([1, 2, 3]), { status: 200 })
  }) as typeof fetch
  await (await handleSpeak(speakReq('Your OTP is 482913 and the key is sk-proj-FAKEfakeFAKEfake1234567890abcd.'), w.speak)).body?.cancel()
  assert.equal(transcript, 'Your OTP is hidden and the key is hidden.')
})

test('an oversized voice request is 413 and costs nothing', async () => {
  const w = world('pro')
  let calls = 0
  w.speak.fetch = (async () => { calls += 1; return new Response(new Uint8Array([1]), { status: 200 }) }) as typeof fetch
  const big = new Request('http://localhost/api/speak', { method: 'POST', headers: { 'content-type': 'application/json', 'x-heykiki-license': KEY }, body: JSON.stringify({ text: 'a', pad: 'x'.repeat(20_000) }) })
  assert.equal((await handleSpeak(big, w.speak)).status, 413)
  assert.equal(calls, 0)
})

test('addresses are counted under a keyed hash, not a plain SHA-256 anyone could reverse', () => {
  const env = { SUPABASE_SECRET_KEY: 'sb_secret_made_up_for_tests_1234567890' }
  const subject = ipSubject('203.0.113.7', env)
  assert.match(subject, /^ip-[0-9a-f]{64}$/)
  assert.notEqual(subject, `ip-${sha256('203.0.113.7')}`)
  assert.equal(subject, ipSubject('203.0.113.7', env))
  assert.notEqual(subject, ipSubject('203.0.113.7', { IP_HASH_SECRET: 'another-secret-for-tests-0001' }))
  assert.notEqual(subject, ipSubject('203.0.113.8', env))
})

test('usage summary counts by a hash of the key, never the key', async () => {
  const w = world('pro')
  await send(w, 2, { prompt: 'Hi' })
  await send(w, 1, { prompt: 'What is this?', image: IMAGE })
  const get = new Request('http://localhost/api/usage', { headers: { 'x-heykiki-license': KEY } })
  const res = await handleUsage(get, { ...w.speak, env: {} })
  assert.equal(res.status, 200)
  const body = await res.json() as { plan: string; trial: boolean; buckets: Record<string, { day: { used: number; limit: number }; month: { used: number } }> }
  assert.equal(body.plan, 'pro')
  assert.equal(body.trial, false)
  assert.deepEqual([body.buckets.chat.day.used, body.buckets.chat.day.limit], [2, 200])
  assert.equal(body.buckets.vision.month.used, 1)
  assert.equal(body.buckets.voice.day.used, 0)
  const subject = usageSubject(who.pro, '1.2.3.4')
  assert.match(subject, /^[0-9a-f]{64}$/)
  assert.ok(!subject.includes(KEY))
  const anonymous = await handleUsage(new Request('http://localhost/api/usage'), { ...w.speak, env: {} })
  assert.equal(anonymous.status, 401)
})
