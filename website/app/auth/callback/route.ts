import { NextResponse } from 'next/server'
import { createClient } from '@/lib/supabase/server'
import { publicOrigin, safeNext } from '@/lib/auth/redirect'

function cookieNext(request: Request): string | undefined {
  const raw = request.headers.get('cookie') ?? ''
  for (const part of raw.split(';')) {
    const [k, ...rest] = part.trim().split('=')
    if (k === 'hk-auth-next') {
      try { return decodeURIComponent(rest.join('=')) } catch { return rest.join('=') }
    }
  }
  return undefined
}

function clearNextCookie(response: NextResponse) {
  response.cookies.set('hk-auth-next', '', { path: '/', maxAge: 0 })
}

// Google → Supabase → here with ?code=…; we trade the code for a session cookie, then go to the account page.
export async function GET(request: Request) {
  const url = new URL(request.url)
  const code = url.searchParams.get('code')
  const next = safeNext(url.searchParams.get('next') ?? cookieNext(request))
  const base = publicOrigin(request, url)

  if (code) {
    const supabase = await createClient()
    const { error } = await supabase.auth.exchangeCodeForSession(code)
    if (!error) {
      const res = NextResponse.redirect(`${base}${next}`)
      clearNextCookie(res)
      return res
    }
  }
  const res = NextResponse.redirect(`${base}/?signin=1&error=1`)
  clearNextCookie(res)
  return res
}
