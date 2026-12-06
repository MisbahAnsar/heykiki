import type { Metadata } from 'next'
import { redirect } from 'next/navigation'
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
  const q = new URLSearchParams({ signin: '1' })
  if (sp.error) q.set('error', '1')
  redirect(`/?${q.toString()}`)
}
