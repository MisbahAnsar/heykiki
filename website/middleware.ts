import { createServerClient } from '@supabase/ssr'
import { NextResponse, type NextRequest } from 'next/server'
import { isOwner, parseAllowlist } from '@/lib/analytics/allowlist'
import { SUPABASE_KEY, SUPABASE_URL, supabaseConfigured } from '@/lib/supabase/env'

// Keeps the sign-in session fresh. Homepage is only matched to recover /?code=…; otherwise it stays static.
//
// For the analytics page and its data routes this is also the FIRST gate: anyone who is not a signed-in, allowlisted owner is
// rewritten to a path that does not exist, so they get the site's ordinary 404 page (byte-for-byte what any unknown address
// returns), not a hint that something is here. The page and every data route check the owner again on their own.
const isPrivate = (p: string) => p === '/analytics' || p.startsWith('/analytics/') || p.startsWith('/api/analytics/')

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

  // `next dev` only: a cookie simulates a signed-in user so this can be tried without Google. Never true in a production build.
  if (priv && process.env.NODE_ENV === 'development') {
    const email = request.cookies.get('hk-dev-user')?.value?.trim().toLowerCase()
    return email && isOwner({ email, email_confirmed_at: 'dev' }, parseAllowlist(process.env.ANALYTICS_ADMIN_EMAILS)) ? NextResponse.next() : hide()
  }

  if (!supabaseConfigured) return priv ? hide() : NextResponse.next()
  let response = NextResponse.next({ request })
  const supabase = createServerClient(SUPABASE_URL, SUPABASE_KEY, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll: (list) => {
        list.forEach(({ name, value }) => request.cookies.set(name, value))
        response = NextResponse.next({ request })
        list.forEach(({ name, value, options }) => response.cookies.set(name, value, options))
      },
    },
  })
  const { data } = await supabase.auth.getUser()
  if (priv && !isOwner(data.user, parseAllowlist(process.env.ANALYTICS_ADMIN_EMAILS))) return hide()
  return response
}

export const config = { matcher: ['/', '/account/:path*', '/login', '/auth/:path*', '/analytics/:path*', '/api/analytics/:path*'] }
