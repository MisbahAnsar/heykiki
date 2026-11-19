import { NextResponse } from 'next/server'
import { createClient } from '@/lib/supabase/server'

// Google → Supabase → here with ?code=…; we trade the code for a session cookie, then go to the account page.
export async function GET(request: Request) {
  const url = new URL(request.url)
  const code = url.searchParams.get('code')
  let next = url.searchParams.get('next') ?? '/account'
  if (!next.startsWith('/') || next.startsWith('//')) next = '/account'   // never redirect off-site

  if (code) {
    const supabase = await createClient()
    const { error } = await supabase.auth.exchangeCodeForSession(code)
    if (!error) {
      const forwarded = request.headers.get('x-forwarded-host')
      const base = process.env.NODE_ENV === 'development' || !forwarded ? url.origin : `https://${forwarded}`
      return NextResponse.redirect(`${base}${next}`)
    }
  }
  return NextResponse.redirect(`${url.origin}/login?error=1`)
}
