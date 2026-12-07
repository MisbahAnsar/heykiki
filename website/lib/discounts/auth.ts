import { isOwner, type AuthUserLike } from '../analytics/allowlist.ts'

export type AdminGate = { ok: true; email: string } | { ok: false }

/**
 * Same rule as /analytics: signed in, confirmed e-mail, on ANALYTICS_ADMIN_EMAILS.
 * Anyone else (signed out, wrong e-mail, empty allowlist) is a 404.
 */
export function adminGate(user: AuthUserLike, allowlist: readonly string[]): AdminGate {
  if (!isOwner(user, allowlist) || !user?.email) return { ok: false }
  return { ok: true, email: user.email.trim().toLowerCase() }
}
