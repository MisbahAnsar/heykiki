// Usage limits per plan. The defaults keep free.ai and Cartesia costs well inside $9 Basic and $14.99 Pro;
// every number can be changed with an env var (names in .env.example) without a code change.
import type { PlanTier } from './plan.ts'

export type Bucket = 'chat' | 'vision' | 'voice'
export type LimitTier = 'basic' | 'pro' | 'trial'
export type Caps = { day: number; month: number }
export type TierLimits = Record<Bucket, Caps>

/** `chat` and `vision` count requests; `voice` counts characters sent to Cartesia. */
export const DEFAULT_LIMITS: Record<LimitTier, TierLimits> = {
  basic: { chat: { day: 60, month: 1_000 }, vision: { day: 15, month: 200 }, voice: { day: 0, month: 0 } },
  pro: { chat: { day: 200, month: 3_000 }, vision: { day: 50, month: 600 }, voice: { day: 15_000, month: 150_000 } },
  // Pro's 7-day free trial. The month cap is seven full days, so the trial can never cost more than that.
  trial: { chat: { day: 60, month: 420 }, vision: { day: 20, month: 140 }, voice: { day: 6_000, month: 42_000 } },
}

/** Requests a minute for one licence (chat and screen vision share it). */
export const DEFAULT_BURST_PER_MINUTE = 12
/** Spoken lines a minute for one licence: one reply can be a few sentences. */
export const DEFAULT_VOICE_BURST_PER_MINUTE = 20
/** Voice characters a day for one unlicensed address (the website preview and the app's introduction). */
export const DEFAULT_PREVIEW_VOICE_DAY = 5_000
/** Voice characters a day for all previews together (about 500 introductions), so the bill has a ceiling. */
export const DEFAULT_PREVIEW_VOICE_GLOBAL_DAY = 100_000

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

/** e.g. LIMIT_PRO_CHAT_DAY, LIMIT_BASIC_VISION_MONTH, LIMIT_TRIAL_VOICE_DAY. */
export function limitsFor(tier: LimitTier, env: Env = {}): TierLimits {
  const d = DEFAULT_LIMITS[tier]
  const caps = (bucket: Bucket): Caps => ({
    day: count(env, `LIMIT_${tier.toUpperCase()}_${bucket.toUpperCase()}_DAY`, d[bucket].day),
    month: count(env, `LIMIT_${tier.toUpperCase()}_${bucket.toUpperCase()}_MONTH`, d[bucket].month),
  })
  // Voice is Pro only: no env var can switch it on for Basic.
  return { chat: caps('chat'), vision: caps('vision'), voice: tier === 'basic' ? { day: 0, month: 0 } : caps('voice') }
}

export const burstPerMinute = (env: Env = {}) => count(env, 'LIMIT_BURST_PER_MINUTE', DEFAULT_BURST_PER_MINUTE)
export const voiceBurstPerMinute = (env: Env = {}) => count(env, 'LIMIT_VOICE_BURST_PER_MINUTE', DEFAULT_VOICE_BURST_PER_MINUTE)
export const previewVoicePerDay = (env: Env = {}) => count(env, 'LIMIT_PREVIEW_VOICE_DAY', DEFAULT_PREVIEW_VOICE_DAY)
export const previewVoiceGlobalPerDay = (env: Env = {}) => count(env, 'LIMIT_PREVIEW_VOICE_GLOBAL_DAY', DEFAULT_PREVIEW_VOICE_GLOBAL_DAY)
