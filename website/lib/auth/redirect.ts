/** Where Google/Supabase may send the browser after sign-in. Never an off-site URL. */

const SITE_HOSTS = new Set(['heykiki.lol', 'www.heykiki.lol'])

/** Apex and www both come back to the canonical live origin. Localhost and preview URLs stay as they are. */
export function canonicalOrigin(origin: string): string {
  try {
    const u = new URL(origin)
    const host = u.hostname.toLowerCase()
    if (SITE_HOSTS.has(host)) return 'https://www.heykiki.lol'
    if (u.protocol === 'http:' || u.protocol === 'https:') return `${u.protocol}//${u.host}`
  } catch { /* ignore */ }
  return origin
}

/**
 * Exact callback URL we send as `redirectTo`. No query string: Supabase's allow-list is an exact match unless you
 * added a wildcard, and `?next=` on this URL is what sent people to the Site URL (localhost) after Google.
 */
export function oauthCallbackUrl(origin: string): string {
  return `${canonicalOrigin(origin)}/auth/callback`
}

/** Only same-site paths. Anything else (or missing) → account. */
export function safeNext(next: string | null | undefined): string {
  if (!next) return '/account'
  if (!next.startsWith('/') || next.startsWith('//') || next.includes('\\') || next.includes('://')) return '/account'
  return next
}

/** Live origin from a request, so the callback never bounces to localhost in production. */
export function publicOrigin(request: Request, fallback: URL, env = process.env.NODE_ENV): string {
  if (env === 'development') return fallback.origin
  const forwarded = request.headers.get('x-forwarded-host')?.split(',')[0]?.trim()
  if (!forwarded) return canonicalOrigin(fallback.origin)
  const host = forwarded.toLowerCase()
  if (SITE_HOSTS.has(host)) return 'https://www.heykiki.lol'
  const proto = request.headers.get('x-forwarded-proto')?.split(',')[0]?.trim() || 'https'
  return `${proto}://${forwarded}`
}
