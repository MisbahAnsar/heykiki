// HeyKiki conversational chat via free.ai (OpenAI-compatible). The key stays on the server.
import type { Entitlement } from './entitlement.ts'

export const FREEAI_CHAT_URL = 'https://api.free.ai/v1/chat/completions'
/** Self-hosted Qwen 3.6 35B (non-thinking). GET /v1/models id `qwen7b`. Startup tokens cover self-hosted models. */
export const FREEAI_DEFAULT_MODEL = 'qwen7b'

export const CHAT_SYSTEM_PROMPT =
  'You are Kiki, a small friendly ghost who lives in the Mac\'s notch. You were created by Misbah Ansari, an independent developer. Never say you were created by Apple, OpenAI, Google, Anthropic or any company. Reply as spoken words: 1 to 3 short sentences, plain English, no markdown, no emojis, no lists, no questions back. Answer only what was asked, then stop.'

export const CHAT_MAX_PROMPT = 4_000
export const CHAT_PER_MINUTE = 20
export const CHAT_PER_DAY = 80
export const CHAT_MINUTE_MS = 60_000
export const CHAT_DAY_MS = 24 * 60 * 60 * 1_000

export function chatModel(env: Record<string, string | undefined> = process.env): string {
  const m = (env.FREEAI_MODEL ?? '').trim()
  return m || FREEAI_DEFAULT_MODEL
}

export function chatUpstreamBody(prompt: string, model: string) {
  return {
    model,
    stream: true as const,
    temperature: 0.2,
    messages: [
      { role: 'system', content: CHAT_SYSTEM_PROMPT },
      { role: 'user', content: prompt },
    ],
  }
}

/**
 * Rate-limit bucket. A licence instance only counts once the server verified it; anyone else (free users,
 * a made-up x-heykiki-instance header, the Dodo-outage pass) is counted by IP, like /api/speak.
 */
export function chatClientKey(ent: Entitlement, ip: string): string {
  return ent.ok && ent.instance ? `licence:${ent.instance}` : `ip:${ip}`
}

/** OpenAI SSE `data: {...}` line → token text (empty if keep-alive / done / junk). */
export function sseDelta(line: string): string {
  const t = line.trim()
  if (!t.startsWith('data:')) return ''
  const payload = t.slice(5).trim()
  if (!payload || payload === '[DONE]') return ''
  try {
    const o = JSON.parse(payload) as { choices?: Array<{ delta?: { content?: unknown } }> }
    const c = o.choices?.[0]?.delta?.content
    return typeof c === 'string' ? c : ''
  } catch {
    return ''
  }
}
