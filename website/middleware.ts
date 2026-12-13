import { createServerClient } from '@supabase/ssr'
import { NextResponse, type NextRequest } from 'next/server'
import { isOwner, ownerAllowlist } from '@/lib/analytics/allowlist'
import { OWNER_HEADER } from '@/lib/analytics/owner-header'
import { SUPABASE_KEY, SUPABASE_URL, supabaseConfigured } from '@/lib/supabase/env'

// Keeps the sign-in session fresh. Homepage is only matched to recover /?code=…; otherwise it stays static.
//
// For the owner pages (and their data routes) this is also the FIRST gate: anyone who is not the signed-in
// owner account is rewritten to a path that does not exist, so they get the site's ordinary 404 page (byte-for-byte what
// any unknown address returns), not a hint that something is here. The page and every data route check the owner again on
// their own (or trust OWNER_HEADER, which is stripped from the client and set here only after a verified check).
const isPrivate = (p: string) =>
  p === '/analytics' || p.startsWith('/analytics/') || p.startsWith('/api/analytics/') ||
  p === '/admin' || p.startsWith('/admin/') || p.startsWith('/api/admin/')

function pass(request: NextRequest, owner: boolean) {
  const headers = new Headers(request.headers)
  headers.delete(OWNER_HEADER)
  if (owner) headers.set(OWNER_HEADER, '1')
  return NextResponse.next({ request: { headers } })
}

export async function middleware(request: NextRequest) {
  const url = request.nextUrl
  // If Site URL is the site root, Supabase returns /?code=… instead of /auth/callback. Send it there.
  if (url.searchParams.has('code') && url.pathname !== '/auth/callback') {
    const dest = url.clone()
    dest.pathname = '/auth/callback'
    return NextResponse.redirect(dest)
  }
  if (url.pathname === '/') return NextResponse.next()

  const priv = isPrivate(url.pathname)
  const hide = () => NextResponse.rewrite(new URL('/not-found-hk', request.url))
  const allow = ownerAllowlist()

  // `next dev` only: a cookie simulates a signed-in user so this can be tried without Google. Never true in a production build.
  if (priv && process.env.NODE_ENV === 'development') {
    const email = request.cookies.get('hk-dev-user')?.value?.trim().toLowerCase()
    const ok = !!(email && isOwner({ email, email_confirmed_at: 'dev' }, allow))
    if (!ok) return hide()
    if (url.pathname === '/analytics' || url.pathname.startsWith('/analytics/')) {
      const dest = url.clone()
      dest.pathname = '/admin'
      return NextResponse.redirect(dest)
    }
    return pass(request, true)
  }

  if (!supabaseConfigured) return priv ? hide() : NextResponse.next()

  const pending: { name: string; value: string; options?: Record<string, unknown> }[] = []
  const supabase = createServerClient(SUPABASE_URL, SUPABASE_KEY, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll: (list) => {
        list.forEach(({ name, value, options }) => {
          request.cookies.set(name, value)
          pending.push({ name, value, options })
        })
      },
    },
  })

  const claims = await supabase.auth.getClaims()
  const c = claims.data?.claims
  let user: { email?: string | null; email_confirmed_at?: string | null; confirmed_at?: string | null } | null =
    !claims.error && c?.email ? { email: c.email, email_confirmed_at: 'jwt' } : null
  const hasSb = request.cookies.getAll().some((ck) => ck.name.startsWith('sb-') && ck.name.includes('-auth-token'))
  if (!user && hasSb) {
    const { data } = await supabase.auth.getUser()
    user = data.user
  }
  const owner = isOwner(user, allow)
  if (priv && !owner) return hide()

  if (owner && (url.pathname === '/analytics' || url.pathname.startsWith('/analytics/'))) {
    const dest = url.clone()
    dest.pathname = '/admin'
    const response = NextResponse.redirect(dest)
    pending.forEach(({ name, value, options }) => response.cookies.set(name, value, options as never))
    return response
  }

  const response = pass(request, priv && owner)
  pending.forEach(({ name, value, options }) => response.cookies.set(name, value, options as never))
  return response
}

export const config = { matcher: ['/', '/account/:path*', '/login', '/auth/:path*', '/analytics', '/analytics/:path*', '/api/analytics/:path*', '/admin', '/admin/:path*', '/api/admin/:path*'] }
