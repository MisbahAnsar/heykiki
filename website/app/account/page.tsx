import type { Metadata } from 'next'
import { redirect } from 'next/navigation'
import { LegalPage } from '@/components/LegalPage'
import { PRO_CHECKOUT_URL } from '@/lib/site'
import { supabaseConfigured } from '@/lib/supabase/env'
import { createClient } from '@/lib/supabase/server'

export const metadata: Metadata = { title: 'Your account', robots: { index: false, follow: false } }
export const dynamic = 'force-dynamic'

export default async function Account() {
  if (!supabaseConfigured) redirect('/login')
  const supabase = await createClient()
  const { data } = await supabase.auth.getUser()
  const user = data.user
  if (!user) redirect('/login')

  // The profile row is created by a database trigger (see supabase/migrations). If the SQL hasn't been run yet we still show the basics.
  const { data: profile } = await supabase.from('profiles').select('plan, created_at').eq('id', user.id).maybeSingle()
  const name = (user.user_metadata?.full_name as string | undefined) ?? ''
  const avatar = (user.user_metadata?.avatar_url as string | undefined) ?? ''
  const plan = profile?.plan === 'pro' ? 'pro' : 'free'

  return (
    <LegalPage title="your account." updated="" hideUpdated intro={`signed in as ${user.email}.`}>
      <section>
        <div className="flex items-center gap-4">
          {avatar && /* eslint-disable-next-line @next/next/no-img-element */ <img src={avatar} alt="" referrerPolicy="no-referrer" className="size-14 rounded-full" />}
          <div>
            <p className="text-[18px] font-semibold text-ink">{name || user.email}</p>
            <p className="text-[14.5px]">plan: <b className="text-ink">{plan}</b></p>
          </div>
        </div>
      </section>
      <section>
        <h2>heykiki pro</h2>
        {plan === 'pro' ? (
          <p>you’re on pro. thank you! your license key was emailed to you when you subscribed. to cancel or ask for a refund, email us.</p>
        ) : (
          <p>start a 7-day free trial to unlock kiki’s voice, briefs, reminders, rewrites and more. <a href={PRO_CHECKOUT_URL} data-track="checkout:account">start free trial</a></p>
        )}
      </section>
      <section>
        <form action="/auth/signout" method="post">
          <button type="submit" data-track="signout:account" className="inline-flex h-11 items-center rounded-full bg-wash px-5 text-[15px] font-medium text-ink transition hover:bg-[#ededea]">sign out</button>
        </form>
      </section>
    </LegalPage>
  )
}
