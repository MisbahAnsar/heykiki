import { NextResponse } from 'next/server'
import { supabaseConfigured } from '@/lib/supabase/env'
import { createClient } from '@/lib/supabase/server'

export async function POST(request: Request) {
  const res = NextResponse.redirect(new URL('/', request.url), { status: 303 })
  if (process.env.NODE_ENV === 'development') {
    res.cookies.set('hk-dev-user', '', { path: '/', maxAge: 0 })
  }
  if (supabaseConfigured) {
    try {
      const supabase = await createClient()
      await supabase.auth.signOut()
    } catch {
      /* still send the user home */
    }
  }
  return res
}
