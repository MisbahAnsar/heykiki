// Who may open the analytics dashboard: an env var (ANALYTICS_ADMIN_EMAILS), read on the server only.

/** "A@x.com, b@y.com ;c@z.com" → ["a@x.com","b@y.com","c@z.com"]. Empty / missing → [] (nobody is an owner). */
export function parseAllowlist(raw: string | null | undefined): string[] {
  if (!raw) return []
  const out = new Set<string>()
  for (const part of raw.split(/[\s,;]+/)) {
    const e = part.trim().toLowerCase()
    if (e.length > 3 && e.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)) out.add(e)
  }
  return [...out]
}

export type AuthUserLike = { email?: string | null; email_confirmed_at?: string | null; confirmed_at?: string | null } | null | undefined

/** Owner = signed in, e-mail confirmed by the identity provider, and on the allowlist (case-insensitive exact match). */
export function isOwner(user: AuthUserLike, allow: readonly string[]): boolean {
  if (!user || !user.email || allow.length === 0) return false
  if (!user.email_confirmed_at && !user.confirmed_at) return false
  return allow.includes(user.email.trim().toLowerCase())
}
