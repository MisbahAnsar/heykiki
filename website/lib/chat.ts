// HeyKiki conversational chat via free.ai (OpenAI-compatible). The key stays on the server.
import type { Entitlement } from './entitlement.ts'

export const FREEAI_CHAT_URL = 'https://api.free.ai/v1/chat/completions'
/** Self-hosted Qwen 3.6 35B (non-thinking). GET /v1/models id `qwen7b`. Startup tokens cover self-hosted models. */
export const FREEAI_DEFAULT_MODEL = 'qwen7b'

export const CHAT_SYSTEM_PROMPT =
  'You are Kiki, a small friendly ghost who lives in the Mac\'s notch. You were created by Misbah Ansari, an independent developer. Never say you were created by Apple, OpenAI, Google, Anthropic or any company. Reply as spoken words: 1 to 2 short sentences, plain English, no markdown, no emojis, no lists. Answer only what was asked, then stop. When the user wants something done on the Mac, call a tool; do not claim you did it without a tool. If the request is unclear, ask one short question. Pure questions get an answer and no tool. Use apple_notes only if they said notes; otherwise save to kiki, or ask where. For a sad mood, play something cheerful with spotify_play.'

export const CHAT_TOOL_NAMES = [
  'browser_search',
  'open_url',
  'open_app',
  'spotify_play',
  'media_control',
  'set_timer',
  'save_note',
] as const

export const CHAT_MAX_PROMPT = 4_000
export const CHAT_PER_MINUTE = 20
export const CHAT_PER_DAY = 80
export const CHAT_MINUTE_MS = 60_000
export const CHAT_DAY_MS = 24 * 60 * 60 * 1_000

export function chatModel(env: Record<string, string | undefined> = process.env): string {
  const m = (env.FREEAI_MODEL ?? '').trim()
  return m || FREEAI_DEFAULT_MODEL
}

/** Upper bound on the tool definitions a client may forward (the app's catalog is about 2 KB). */
export const CHAT_MAX_TOOLS_JSON = 8_000

/**
 * Keeps only allowlisted tools, one per name, and drops the lot if it is oversized, so a client can't
 * pad free.ai requests with huge tool schemas. Chat still works without tools.
 */
export function filterChatTools(tools: unknown): unknown[] | undefined {
  if (!Array.isArray(tools) || tools.length === 0) return undefined
  const out: unknown[] = []
  const seen = new Set<string>()
  for (const t of tools) {
    const name = (t as { function?: { name?: unknown } } | null)?.function?.name
    if (typeof name === 'string' && (CHAT_TOOL_NAMES as readonly string[]).includes(name) && !seen.has(name)) {
      seen.add(name)
      out.push(t)
    }
  }
  if (!out.length) return undefined
  let size = 0
  try { size = JSON.stringify(out).length } catch { return undefined }
  return size <= CHAT_MAX_TOOLS_JSON ? out : undefined
}

export function chatUpstreamBody(prompt: string, model: string, tools?: unknown[]) {
  const body: {
    model: string
    stream: true
    temperature: number
    messages: Array<{ role: string; content: string }>
    tools?: unknown[]
    tool_choice?: 'auto'
  } = {
    model,
    stream: true,
    temperature: 0.2,
    messages: [
      { role: 'system', content: CHAT_SYSTEM_PROMPT },
      { role: 'user', content: prompt },
    ],
  }
  if (tools && tools.length) {
    body.tools = tools
    body.tool_choice = 'auto'
  }
  return body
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
