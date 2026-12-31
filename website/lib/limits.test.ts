import test from 'node:test'
import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
import {
  DEFAULT_LIMITS, DEFAULT_PREVIEW_VOICE_DAY, DEFAULT_PREVIEW_VOICE_GLOBAL_DAY, SCREEN_VISION_ENABLED,
  limitsFor, limitTier, previewVoiceGlobalPerDay,
} from './limits.ts'
import { handleChat, type ChatDeps } from './chat-handler.ts'
import { handleSpeak, type SpeakDeps } from './speak-handler.ts'
import { handleUsage } from './usage-handler.ts'
import { memoryUsageStore, type UsageStore } from './usage/store.ts'
import { ipSubject, sha256, usageSubject } from './usage/meter.ts'
import { CHAT_MAX_IMAGE_CHARS, CHAT_THINKING_TOKENS, ASSIST_SYSTEM_PROMPT } from './chat.ts'
import type { Entitlement } from './entitlement.ts'
import { CHAT_TOOL_CATALOG } from './chat-tools.ts'
import { OWNER_LICENSE_EMAIL, OWNER_LICENSE_HASH, isUnlimitedLicense } from './owner-license.ts'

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

const sse = () => new Response('data: {"type":"response.completed","response":{"output":[]}}\n\n', { status: 200, headers: { 'content-type': 'text/event-stream' } })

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
    env: { OPENAI_API_KEY: 'openai-test-key', CARTESIA_API_KEY: 'c', CARTESIA_VOICE_ID: 'v', ...env },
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

/** A day's worth of voice in the longest lines the server takes, so exactly `chars` characters are spent. */
async function speak(w: ReturnType<typeof world>, chars: number) {
  for (let left = chars; left > 0; left -= 600) {
    const res = await handleSpeak(speakReq('a'.repeat(Math.min(600, left))), w.speak)
    assert.equal(res.status, 200, `${chars - left} characters in`)
    await res.body?.cancel()
    w.time.advance(5_000)
  }
}

const used = async (w: ReturnType<typeof world>) =>
  (await (await handleUsage(new Request('http://localhost/api/usage', { headers: { 'x-heykiki-license': KEY } }), { ...w.speak, env: w.chat.env })).json()) as {
    plan: string; trial: boolean; buckets: Record<'chat' | 'vision' | 'voice', { day: { used: number; limit: number }; month: { used: number; limit: number } }>
  }

async function refusal(res: Response) {
  assert.equal(res.status, 429)
  return await res.json() as { code: string; bucket: string; period: string; plan: string; remaining: number; resetAt: string; error: string }
}

test('default limits', () => {
  const off = { day: 0, month: 0 }
  assert.deepEqual(DEFAULT_LIMITS.basic, { chat: { day: 80, month: 1500 }, search: { day: 5, month: 60 }, vision: off, voice: off })
  assert.deepEqual(DEFAULT_LIMITS.pro, { chat: { day: 250, month: 3000 }, search: { day: 15, month: 150 }, vision: off, voice: { day: 2_000, month: 35_000 } })
  assert.deepEqual(DEFAULT_LIMITS.trial, { chat: { day: 60, month: 420 }, search: { day: 5, month: 30 }, vision: off, voice: { day: 1_500, month: 10_000 } })
  assert.equal(DEFAULT_PREVIEW_VOICE_DAY, 5_000)
  assert.equal(DEFAULT_PREVIEW_VOICE_GLOBAL_DAY, 20_000)
  assert.equal(SCREEN_VISION_ENABLED, false)
  assert.equal(limitTier('pro', true), 'trial')
  assert.equal(limitTier('basic', false), 'basic')
  assert.equal(limitTier('none', false), null)
})

test('a LIMIT_* env var wins over the default; Basic voice and paused screen vision stay off', () => {
  const env = { LIMIT_PRO_CHAT_DAY: '5', LIMIT_PRO_VOICE_MONTH: '150000', LIMIT_BASIC_VOICE_DAY: '900', LIMIT_PRO_VISION_DAY: '50', LIMIT_TRIAL_CHAT_MONTH: 'junk', LIMIT_PREVIEW_VOICE_GLOBAL_DAY: '100000' }
  assert.equal(limitsFor('pro', env).chat.day, 5)
  assert.equal(limitsFor('pro', env).voice.month, 150_000)
  assert.equal(limitsFor('basic', env).voice.day, 0)
  assert.equal(limitsFor('pro', env).vision.day, 0)
  assert.equal(limitsFor('trial', env).chat.month, DEFAULT_LIMITS.trial.chat.month)
  assert.equal(previewVoiceGlobalPerDay(env), 100_000)
  assert.equal(previewVoiceGlobalPerDay({}), 20_000)
})

for (const tier of ['basic', 'pro', 'trial'] as const) {
  const caps = DEFAULT_LIMITS[tier]

  test(`${tier}: chat ${caps.chat.day + 1} in a day is refused, and midnight UTC resets`, async () => {
    const w = world(tier)
    await send(w, caps.chat.day, { prompt: 'Hi' })
    const body = await refusal(await handleChat(chatReq({ prompt: 'Hi' }), w.chat))
    assert.deepEqual([body.code, body.bucket, body.period, body.plan, body.remaining], ['limit_reached', 'chat', 'day', tier, 0])
    assert.equal(body.resetAt, '2026-12-14T00:00:00.000Z')
    assert.match(body.error, /Daily chat/)
    w.time.advance(24 * 3600 * 1000)
    await send(w, 1, { prompt: 'Hi' })
  })

  test(`${tier}: chat ${caps.chat.month + 1} in a month is refused until the next month`, async () => {
    // The day cap is raised out of the way, so only the default month cap is under test.
    const w = world(tier, { [`LIMIT_${tier.toUpperCase()}_CHAT_DAY`]: String(caps.chat.month + 10) })
    await send(w, caps.chat.month, { prompt: 'Hi' })
    const body = await refusal(await handleChat(chatReq({ prompt: 'Hi' }), w.chat))
    assert.deepEqual([body.bucket, body.period], ['chat', 'month'])
    assert.equal(body.resetAt, '2027-01-01T00:00:00.000Z')
    assert.match(body.error, /Monthly chat/)
  })
}

for (const tier of ['pro', 'trial'] as const) {
  const caps = DEFAULT_LIMITS[tier].voice

  test(`${tier} voice: refused past ${caps.day} characters a day`, async () => {
    const w = world(tier)
    await speak(w, caps.day)
    const body = await refusal(await handleSpeak(speakReq('a'), w.speak))
    assert.deepEqual([body.code, body.bucket, body.period, body.remaining], ['limit_reached', 'voice', 'day', 0])
  })

  test(`${tier} voice: refused past ${caps.month} characters a month`, async () => {
    // Early in the month, so a new day can be started as often as the month cap needs.
    const w = world(tier)
    w.time.advance(-12 * 24 * 3600 * 1000)
    for (let left = caps.month; left > 0; left -= caps.day) {
      await speak(w, Math.min(left, caps.day))
      w.time.advance(24 * 3600 * 1000)
    }
    const body = await refusal(await handleSpeak(speakReq('a'), w.speak))
    assert.deepEqual([body.bucket, body.period], ['voice', 'month'])
    assert.match(body.error, /Monthly voice/)
  })
}

test('burst: the 13th request within a minute is refused', async () => {
  const w = world('pro')
  for (let i = 0; i < 12; i++) await (await handleChat(chatReq({ prompt: 'Hi' }), w.chat)).body?.cancel()
  const res = await handleChat(chatReq({ prompt: 'Hi' }), w.chat)
  assert.equal(res.status, 429)
  assert.equal(((await res.json()) as { bucket: string }).bucket, 'burst')
  w.time.advance(61_000)
  await send(w, 1, { prompt: 'Hi' })
})

test('oversized or malformed images are still refused and cost nothing', async () => {
  const w = world('basic')
  const big = `data:image/jpeg;base64,${'A'.repeat(CHAT_MAX_IMAGE_CHARS)}`
  const res = await handleChat(chatReq({ prompt: 'Hi', image: big }), w.chat)
  assert.equal(res.status, 413)
  const bad = await handleChat(chatReq({ prompt: 'Hi', image: 'https://example.com/a.png' }), w.chat)
  assert.equal(bad.status, 400)
  const huge = await handleChat(chatReq({ prompt: 'Hi' }, { 'content-length': '2000000' }), w.chat)
  assert.equal(huge.status, 413)
  assert.equal(w.sent.length, 0)
  assert.equal((await used(w)).buckets.chat.day.used, 0)
})

test('a failed upstream call is not counted', async () => {
  const w = world('basic', { LIMIT_BASIC_CHAT_DAY: '1' })
  const ok = w.chat.fetch
  w.chat.fetch = (async () => new Response('no', { status: 500 })) as typeof fetch
  assert.equal((await handleChat(chatReq({ prompt: 'What is this?', image: IMAGE }), w.chat)).status, 502)
  w.chat.fetch = ok
  await send(w, 1, { prompt: 'What is this?', image: IMAGE })
})

test('screen vision paused: a picture is never sent on, and the request is counted as chat', async () => {
  const w = world('pro')
  const tool = { type: 'function', function: { name: 'open_url', parameters: { type: 'object' } } }
  const context = { app: 'Safari', window: 'Invoice', extra: 'dropped' }
  await send(w, 1, { prompt: 'explain this', image: IMAGE, context, tools: [tool] })
  const [{ url, auth, body }] = w.sent
  assert.equal(url, 'https://api.openai.com/v1/responses')
  assert.equal(auth, 'Bearer openai-test-key')
  assert.equal(body.model, 'gpt-6-luna')
  assert.equal(body.max_output_tokens, 500 + CHAT_THINKING_TOKENS)
  assert.equal(body.tools, undefined)
  assert.equal(body.instructions, ASSIST_SYSTEM_PROMPT)
  // Words only: no picture anywhere in what left the server.
  assert.equal(typeof body.input[0].content, 'string')
  assert.doesNotMatch(JSON.stringify(body), /image_url|input_image|data:image|AAAAAAAAAA/)
  const text = body.input[0].content as string
  assert.match(text, /App: Safari/)
  assert.match(text, /explain this$/)
  assert.doesNotMatch(text, /dropped/)
  const { buckets } = await used(w)
  assert.deepEqual([buckets.chat.day.used, buckets.chat.month.used], [1, 1])
  assert.deepEqual([buckets.vision.day.used, buckets.vision.day.limit, buckets.vision.month.used, buckets.vision.month.limit], [0, 0, 0, 0])
})

test('a picture request stops at the chat cap, not a screen cap', async () => {
  const w = world('basic', { LIMIT_BASIC_CHAT_DAY: '1' })
  await send(w, 1, { prompt: 'What is this?', image: IMAGE })
  assert.equal((await refusal(await handleChat(chatReq({ prompt: 'What is this?', image: IMAGE }), w.chat))).bucket, 'chat')
})

test('selected text still uses the screen-and-selection prompt, without tools', async () => {
  const w = world('pro')
  const tool = { type: 'function', function: { name: 'open_url', parameters: { type: 'object' } } }
  await send(w, 1, { prompt: 'fix this', context: { selection: 'teh end' }, tools: [tool] })
  const [{ body }] = w.sent
  assert.equal(body.instructions, ASSIST_SYSTEM_PROMPT)
  assert.equal(body.tools, undefined)
  assert.match(body.input[0].content as string, /teh end/)
})

test('a plain request from the app: words, tools and the token cap', async () => {
  const w = world('pro')
  const tool = { type: 'function', function: { name: 'open_url', parameters: { type: 'object' } } }
  await send(w, 1, { prompt: 'open example.com', tools: [tool] })
  const [{ body }] = w.sent
  assert.equal(body.input[0].content, 'open example.com')
  assert.equal(body.max_output_tokens, 400 + CHAT_THINKING_TOKENS)
  assert.deepEqual(body.tools.map((t: { name: string }) => t.name), ['open_url'])
  assert.deepEqual(body.tools[0].parameters, CHAT_TOOL_CATALOG.find((t) => t.function.name === 'open_url')?.function.parameters)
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
  const body = await res.json() as { plan: string; trial: boolean; buckets: Record<string, { day: { used: number; limit: number }; month: { used: number; limit: number } }> }
  assert.equal(body.plan, 'pro')
  assert.equal(body.trial, false)
  assert.deepEqual([body.buckets.chat.day.used, body.buckets.chat.day.limit], [3, 250])
  assert.deepEqual([body.buckets.chat.month.used, body.buckets.chat.month.limit], [3, 3000])
  assert.deepEqual([body.buckets.voice.day.limit, body.buckets.voice.month.limit], [2000, 35_000])
  assert.deepEqual([body.buckets.vision.day.used, body.buckets.vision.day.limit, body.buckets.vision.month.used], [0, 0, 0])
  assert.equal(body.buckets.voice.day.used, 0)
  const subject = usageSubject(who.pro, '1.2.3.4')
  assert.match(subject, /^[0-9a-f]{64}$/)
  assert.ok(!subject.includes(KEY))
  const anonymous = await handleUsage(new Request('http://localhost/api/usage'), { ...w.speak, env: {} })
  assert.equal(anonymous.status, 401)
})

test('the Mac app carries the same numbers, day and month', () => {
  const swift = readFileSync(new URL('../../Sources/NudgeCore/Plan.swift', import.meta.url), 'utf8')
  const app = (name: string) => Number(new RegExp(`static let ${name} = ([0-9_]+)`).exec(swift)?.[1].replaceAll('_', ''))
  for (const [tier, limits] of Object.entries(DEFAULT_LIMITS)) {
    assert.deepEqual([app(`${tier}ChatPerDay`), app(`${tier}ChatPerMonth`)], [limits.chat.day, limits.chat.month], `${tier} chat`)
    assert.deepEqual([app(`${tier}LookUpsPerDay`), app(`${tier}LookUpsPerMonth`)], [limits.search.day, limits.search.month], `${tier} look-ups`)
    if (tier === 'basic') continue
    assert.deepEqual([app(`${tier}VoicePerDay`), app(`${tier}VoicePerMonth`)], [limits.voice.day, limits.voice.month], `${tier} voice`)
  }
})

test('only the owner licence hash or email is unlimited', () => {
  assert.equal(isUnlimitedLicense(OWNER_LICENSE_HASH), true)
  assert.equal(isUnlimitedLicense('not-the-owner', OWNER_LICENSE_EMAIL), true)
  assert.equal(isUnlimitedLicense('not-the-owner', 'someone@example.com'), false)
  assert.equal(isUnlimitedLicense(undefined), false)
})

test('owner licence stays unlimited past the trial caps', async () => {
  const w = world('trial')
  const owner = { ok: true as const, plan: 'pro' as const, trial: true, instance: 'i-owner', keyHash: OWNER_LICENSE_HASH }
  w.chat.entitlementFor = async () => owner
  w.speak.entitlementFor = async () => owner
  await speak(w, DEFAULT_LIMITS.trial.voice.day + 600)
  await send(w, DEFAULT_LIMITS.trial.chat.day + 1, { prompt: 'Hi' })
  const res = await handleUsage(new Request('http://localhost/api/usage', { headers: { 'x-heykiki-license': KEY } }), { ...w.speak, env: {} })
  assert.equal(res.status, 200)
  const body = await res.json() as { trial: boolean; unlimited: boolean; buckets: { voice: { day: { limit: number } }; chat: { day: { limit: number } } } }
  assert.equal(body.unlimited, true)
  assert.equal(body.trial, false)
  assert.equal(body.buckets.voice.day.limit, 1_000_000_000)
  assert.equal(body.buckets.chat.day.limit, 1_000_000_000)
})
