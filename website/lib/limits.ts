// Usage limits per plan, a day and a month. A cloud chat (OpenAI) costs about $0.0003 to $0.001 now that the model thinks
// first (chat-effort.ts), and never more than $0.0025, which is every token the request allows; voice (Cartesia) costs
// about $0.045 per 1,000 characters; a web look-up (chat-lookup.ts) costs $0.01 a search and at most two searches, so $0.01
// to $0.02 on top of its chat. At every cap, with every chat and look-up as dear as it can be, Basic costs about $4.95 a
// month and Pro about $12.10; typically it is under half of that. Estimates from the published prices of December 2026: the
// `usage` log lines have the real token and search counts. Every number can be changed with an env var (names in
// .env.example) without a code change.
import type { PlanTier } from './plan.ts'

export type Bucket = 'chat' | 'search' | 'vision' | 'voice'
export type LimitTier = 'basic' | 'pro' | 'trial'
export type Caps = { day: number; month: number }
export type TierLimits = Record<Bucket, Caps>

/**
 * Screen vision is paused: while false, a request that carries a screenshot (apps up to 1.0.0 (15)) is answered from
 * its words alone and counted as chat, the image is never sent to the model provider, and every plan's vision cap is 0.
 * To bring it back: set this to true, give `vision` its caps again in DEFAULT_LIMITS, check that the model takes
 * images, and set ScreenVision.isEnabled in the Mac app (Sources/NudgeCore/ScreenContext.swift).
 */
export const SCREEN_VISION_ENABLED: boolean = false

/**
 * `chat` and `vision` count requests; `voice` counts characters sent to Cartesia. `search` counts the answers Kiki looked up
 * on the web, which count as a chat too. With none left she still answers, and opens a search in the browser for the rest.
 */
export const DEFAULT_LIMITS: Record<LimitTier, TierLimits> = {
  basic: { chat: { day: 80, month: 1_500 }, search: { day: 5, month: 60 }, vision: { day: 0, month: 0 }, voice: { day: 0, month: 0 } },
  pro: { chat: { day: 250, month: 3_000 }, search: { day: 15, month: 150 }, vision: { day: 0, month: 0 }, voice: { day: 2_000, month: 35_000 } },
  // Pro's 7-day free trial. Its caps are about seven days' worth, so a trial can't cost much more than that.
  trial: { chat: { day: 60, month: 420 }, search: { day: 5, month: 30 }, vision: { day: 0, month: 0 }, voice: { day: 1_500, month: 10_000 } },
}

/**
 * A ceiling on cloud chats for everybody together, a day and a month: whatever happens to the per-licence limits
 * (shared keys, many trials, a bug), OpenAI cannot be billed past this. At most $0.0025 a chat, so the day is at most
 * about $38 and the month about $625; at a typical chat it is a quarter of that.
 */
export const DEFAULT_GLOBAL_CHAT: Caps = { day: 15_000, month: 250_000 }

/**
 * The same ceiling for web look-ups: at most $0.02 each in search fees, so about $10 a day and $160 a month. Past it nobody is
 * refused anything: she opens a search in the browser instead. LIMIT_GLOBAL_SEARCH_DAY=0 switches look-ups off.
 */
export const DEFAULT_GLOBAL_SEARCH: Caps = { day: 500, month: 8_000 }

/** Requests a minute for one licence (chat and screen vision share it). */
export const DEFAULT_BURST_PER_MINUTE = 12
/** Spoken lines a minute for one licence: one reply can be a few sentences. */
export const DEFAULT_VOICE_BURST_PER_MINUTE = 20
/** Voice characters a day for one unlicensed address (the website preview and the app's introduction). */
export const DEFAULT_PREVIEW_VOICE_DAY = 5_000
/** Voice characters a day for all previews together (about 100 introductions), so the bill has a ceiling. */
export const DEFAULT_PREVIEW_VOICE_GLOBAL_DAY = 20_000

type Env = Record<string, string | undefined>

function count(env: Env, name: string, fallback: number): number {
  const raw = (env[name] ?? '').trim()
  if (!raw) return fallback
  const n = Number(raw)
  return Number.isInteger(n) && n >= 0 ? n : fallback
}

export function limitTier(plan: PlanTier, trial: boolean): LimitTier | null {
  if (plan === 'basic') return 'basic'
  if (plan === 'pro') return trial ? 'trial' : 'pro'
  return null
}

/** e.g. LIMIT_PRO_CHAT_DAY, LIMIT_BASIC_CHAT_MONTH, LIMIT_TRIAL_VOICE_DAY. */
/** Caps high enough that the owner test licence is not stopped by a day or month counter. */
export const UNLIMITED_LIMITS: TierLimits = {
  chat: { day: 1_000_000_000, month: 1_000_000_000 },
  search: { day: 1_000_000_000, month: 1_000_000_000 },
  vision: { day: 0, month: 0 },
  voice: { day: 1_000_000_000, month: 1_000_000_000 },
}

export const UNLIMITED_BURST_PER_MINUTE = 10_000

export function limitsFor(tier: LimitTier, env: Env = {}): TierLimits {
  const d = DEFAULT_LIMITS[tier]
  const caps = (bucket: Bucket): Caps => ({
    day: count(env, `LIMIT_${tier.toUpperCase()}_${bucket.toUpperCase()}_DAY`, d[bucket].day),
    month: count(env, `LIMIT_${tier.toUpperCase()}_${bucket.toUpperCase()}_MONTH`, d[bucket].month),
  })
  // Voice is Pro only: no env var can switch it on for Basic, and none can switch paused screen vision on.
  const off = { day: 0, month: 0 }
  const everyone = globalSearchCaps(env)
  return {
    chat: caps('chat'), search: everyone.day > 0 && everyone.month > 0 ? caps('search') : off, vision: SCREEN_VISION_ENABLED ? caps('vision') : off,
    voice: tier === 'basic' ? off : caps('voice'),
  }
}

export const burstPerMinute = (env: Env = {}) => count(env, 'LIMIT_BURST_PER_MINUTE', DEFAULT_BURST_PER_MINUTE)
export const voiceBurstPerMinute = (env: Env = {}) => count(env, 'LIMIT_VOICE_BURST_PER_MINUTE', DEFAULT_VOICE_BURST_PER_MINUTE)
export const previewVoicePerDay = (env: Env = {}) => count(env, 'LIMIT_PREVIEW_VOICE_DAY', DEFAULT_PREVIEW_VOICE_DAY)
export const previewVoiceGlobalPerDay = (env: Env = {}) => count(env, 'LIMIT_PREVIEW_VOICE_GLOBAL_DAY', DEFAULT_PREVIEW_VOICE_GLOBAL_DAY)
export const globalChatCaps = (env: Env = {}): Caps => ({
  day: count(env, 'LIMIT_GLOBAL_CHAT_DAY', DEFAULT_GLOBAL_CHAT.day),
  month: count(env, 'LIMIT_GLOBAL_CHAT_MONTH', DEFAULT_GLOBAL_CHAT.month),
})
export const globalSearchCaps = (env: Env = {}): Caps => ({
  day: count(env, 'LIMIT_GLOBAL_SEARCH_DAY', DEFAULT_GLOBAL_SEARCH.day),
  month: count(env, 'LIMIT_GLOBAL_SEARCH_MONTH', DEFAULT_GLOBAL_SEARCH.month),
})
