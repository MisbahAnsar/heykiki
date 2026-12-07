const KEYISH = /dodo_(?:test|live)_[A-Za-z0-9._-]+|Bearer\s+\S+/gi
const AUTH_STATUSES = new Set([401, 403])

export const INVALID_KEY_MESSAGE = 'API key is invalid or missing the Discounts permission'
export const MISSING_KEY_MESSAGE = 'Dodo API key not configured'

export function scrubSecrets(text: string): string {
  return text.replace(KEYISH, '[redacted]')
}

function asMessage(v: unknown): string | null {
  if (typeof v === 'string') {
    const t = v.trim()
    return t ? scrubSecrets(t).slice(0, 400) : null
  }
  if (v && typeof v === 'object') {
    const o = v as Record<string, unknown>
    return asMessage(o.message) ?? asMessage(o.error) ?? asMessage(o.detail) ?? asMessage(o.msg)
  }
  return null
}

/** Plain text for the admin UI. Never includes the API key. 401/403 get a fixed sentence. */
export function dodoErrorMessage(status: number, body: unknown): string {
  if (AUTH_STATUSES.has(status)) return INVALID_KEY_MESSAGE
  return asMessage(body) ?? `Dodo request failed (${status})`
}
