import type { Metadata } from 'next'
import { redirect } from 'next/navigation'
import { LegalPage } from '@/components/LegalPage'
import { GoogleButton } from '@/components/GoogleButton'
import { supabaseConfigured } from '@/lib/supabase/env'
import { createClient } from '@/lib/supabase/server'

export const metadata: Metadata = { title: 'Sign in', robots: { index: false, follow: false } }
export const dynamic = 'force-dynamic'

export default async function Login({ searchParams }: { searchParams: Promise<{ error?: string; next?: string }> }) {
  const sp = await searchParams
  if (supabaseConfigured) {
    const supabase = await createClient()
    const { data } = await supabase.auth.getUser()
    if (data.user) redirect('/account')
  }
  return (
    <LegalPage
      title="sign in."
      updated=""
      hideUpdated
      intro="sign in with google to see your heykiki account, your plan and your license key. the free app never needs an account."
    >
      {sp.error && <p className="rounded-2xl bg-wash p-4 text-[15px] text-ink">sign-in didn’t finish. please try again.</p>}
      {supabaseConfigured ? <GoogleButton next="/account" /> : <p>sign-in isn’t set up on this server yet.</p>}
      <p className="text-[14px] text-ink-3">
        we store your email, name and profile picture from google, and when you joined and last visited, to show your account and count our users. see the <a href="/privacy">privacy page</a>.
      </p>
    </LegalPage>
  )
}
