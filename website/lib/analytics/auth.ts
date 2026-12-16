import 'server-only'
import { cache } from 'react'
import { cookies } from 'next/headers'
import { createHash } from 'node:crypto'
import { createClient } from '../supabase/server'
import { supabaseConfigured } from '../supabase/env'
import { isOwner, ownerAllowlist, type AuthUserLike } from './allowlist.ts'

export type AuthUser = NonNullable<AuthUserLike> & { id: string }

/** Is there anything that looks like a sign-in cookie? Lets the collector skip the Supabase lookup for anonymous visitors. */
async function hasSessionCookie(): Promise<boolean> {
  const store = await cookies()
  if (process.env.NODE_ENV === 'development' && store.get('hk-dev-user')) return true
  return store.getAll().some((c) => c.name.startsWith('sb-') && c.name.includes('-auth-token'))
}

/** The signed-in user, verified with Supabase (never trusted from the client), or null. */
export const getAuthUser = cache(async function getAuthUser(): Promise<AuthUser | null> {
  if (!(await hasSessionCookie())) return null

  // `next dev` only: a cookie `hk-dev-user=<email>` simulates a signed-in user so the owner check and the user timelines can
  // be tried locally without Google. NODE_ENV is fixed when the server starts; this block does not exist in production builds.
  if (process.env.NODE_ENV === 'development') {
    const email = (await cookies()).get('hk-dev-user')?.value?.trim().toLowerCase()
    if (email && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      const h = createHash('sha1').update(email).digest('hex')
      const id = `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-8${h.slice(17, 20)}-${h.slice(20, 32)}`
      ;(await import('./store-memory.ts')).rememberProfile(id, email)
      return { id, email, email_confirmed_at: 'dev' }
    }
  }

  if (!supabaseConfigured) return null
  try {
    const supabase = await createClient()
    const claims = await supabase.auth.getClaims()
    const c = claims.data?.claims
    if (!claims.error && c?.email && c.sub) {
      return { id: c.sub, email: c.email, email_confirmed_at: 'jwt' }
    }
    const { data, error } = await supabase.auth.getUser()
    if (error || !data.user) return null
    const u = data.user
    return { id: u.id, email: u.email ?? null, email_confirmed_at: u.email_confirmed_at ?? null, confirmed_at: u.confirmed_at ?? null }
  } catch {
    return null
  }
})

export function ownerEmails(): string[] {
  return ownerAllowlist()
}

/**
 * True only for the confirmed owner account. Server-side only. Always checks the session itself (locally, against Supabase's
 * public signing key) and never takes the middleware's word for it: a request that got round the middleware could claim
 * anything in its headers.
 */
export async function currentUserIsOwner(): Promise<boolean> {
  return isOwner(await getAuthUser(), ownerEmails())
}
