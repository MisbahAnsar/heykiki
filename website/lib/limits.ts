// Usage limits per plan, a day and a month. A cloud chat (OpenAI) costs about $0.0002 to $0.0007; voice (Cartesia)
// about $0.045 per 1,000 characters, so voice is what these caps hold down: at every cap Basic costs about $1.05 a
// month and Pro about $3.68. Every number can be changed with an env var (names in .env.example) without a code change.
import type { PlanTier } from './plan.ts'

export type Bucket = 'chat' | 'vision' | 'voice'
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

/** `chat` and `vision` count requests; `voice` counts characters sent to Cartesia. */
export const DEFAULT_LIMITS: Record<LimitTier, TierLimits> = {
  basic: { chat: { day: 80, month: 1_500 }, vision: { day: 0, month: 0 }, voice: { day: 0, month: 0 } },
  pro: { chat: { day: 250, month: 3_000 }, vision: { day: 0, month: 0 }, voice: { day: 2_000, month: 35_000 } },
  // Pro's 7-day free trial. Its caps are about seven days' worth, so a trial can't cost much more than that.
  trial: { chat: { day: 60, month: 420 }, vision: { day: 0, month: 0 }, voice: { day: 1_500, month: 10_000 } },
}

/**
 * A ceiling on cloud chats for everybody together, a day and a month: whatever happens to the per-licence limits
 * (shared keys, many trials, a bug), OpenAI cannot be billed past this. About $0.0002 to $0.0007 a chat, so the day
 * is at most about $10 and the month about $175.
 */
export const DEFAULT_GLOBAL_CHAT: Caps = { day: 15_000, month: 250_000 }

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
export function limitsFor(tier: LimitTier, env: Env = {}): TierLimits {
  const d = DEFAULT_LIMITS[tier]
  const caps = (bucket: Bucket): Caps => ({
    day: count(env, `LIMIT_${tier.toUpperCase()}_${bucket.toUpperCase()}_DAY`, d[bucket].day),
    month: count(env, `LIMIT_${tier.toUpperCase()}_${bucket.toUpperCase()}_MONTH`, d[bucket].month),
  })
  // Voice is Pro only: no env var can switch it on for Basic, and none can switch paused screen vision on.
  const off = { day: 0, month: 0 }
  return { chat: caps('chat'), vision: SCREEN_VISION_ENABLED ? caps('vision') : off, voice: tier === 'basic' ? off : caps('voice') }
}

export const burstPerMinute = (env: Env = {}) => count(env, 'LIMIT_BURST_PER_MINUTE', DEFAULT_BURST_PER_MINUTE)
export const voiceBurstPerMinute = (env: Env = {}) => count(env, 'LIMIT_VOICE_BURST_PER_MINUTE', DEFAULT_VOICE_BURST_PER_MINUTE)
export const previewVoicePerDay = (env: Env = {}) => count(env, 'LIMIT_PREVIEW_VOICE_DAY', DEFAULT_PREVIEW_VOICE_DAY)
export const previewVoiceGlobalPerDay = (env: Env = {}) => count(env, 'LIMIT_PREVIEW_VOICE_GLOBAL_DAY', DEFAULT_PREVIEW_VOICE_GLOBAL_DAY)
export const globalChatCaps = (env: Env = {}): Caps => ({
  day: count(env, 'LIMIT_GLOBAL_CHAT_DAY', DEFAULT_GLOBAL_CHAT.day),
  month: count(env, 'LIMIT_GLOBAL_CHAT_MONTH', DEFAULT_GLOBAL_CHAT.month),
})
