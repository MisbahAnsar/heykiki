// Who may open /admin and /analytics. One confirmed Google account, fixed here.
// ANALYTICS_ADMIN_EMAILS is ignored so a deploy setting cannot add another admin.

/** The only account that can open the owner pages. */
export const OWNER_EMAIL = 'misbaansari444@gmail.com'

export function ownerAllowlist(): string[] {
  return [OWNER_EMAIL]
}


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
