'use client'

import { useState } from 'react'
import { createClient } from '@/lib/supabase/client'
import { oauthCallbackUrl, safeNext } from '@/lib/auth/redirect'

export function GoogleButton({ next = '/account', className = '' }: { next?: string; className?: string }) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  return (
    <div>
      <button
        type="button"
        data-track="signin:google"
        disabled={busy}
        onClick={async () => {
          setBusy(true); setError('')
          // redirectTo must be an exact allow-listed URL (no ?next=). Where to land after is a short-lived cookie.
          document.cookie = `hk-auth-next=${encodeURIComponent(safeNext(next))}; Path=/; Max-Age=600; SameSite=Lax`
          const { error } = await createClient().auth.signInWithOAuth({
            provider: 'google',
            options: { redirectTo: oauthCallbackUrl(window.location.origin) },
          })
          if (error) { setError('could not start sign-in. please try again.'); setBusy(false) }
        }}
        className={`inline-flex h-12 items-center justify-center gap-3 rounded-full border border-line bg-white px-6 text-[15.5px] font-medium text-ink shadow-[0_1px_2px_rgb(0_0_0/0.06)] transition hover:bg-[#fafaf8] disabled:opacity-60 ${className}`}
      >
        <svg viewBox="0 0 48 48" className="size-5" aria-hidden="true">
          <path fill="#EA4335" d="M24 9.5c3.5 0 6.6 1.2 9.1 3.6l6.8-6.8C35.8 2.4 30.3 0 24 0 14.6 0 6.5 5.4 2.6 13.2l7.9 6.1C12.4 13.6 17.7 9.5 24 9.5z" />
          <path fill="#4285F4" d="M46.5 24.5c0-1.6-.1-3.1-.4-4.5H24v9h12.7c-.6 3-2.3 5.5-4.8 7.2l7.6 5.9c4.4-4.1 7-10.1 7-17.6z" />
          <path fill="#FBBC05" d="M10.5 28.7c-.5-1.4-.8-3-.8-4.7s.3-3.2.8-4.7l-7.9-6.1C.9 16.4 0 20.1 0 24s.9 7.6 2.6 10.8l7.9-6.1z" />
          <path fill="#34A853" d="M24 48c6.3 0 11.8-2.1 15.7-5.7l-7.6-5.9c-2.1 1.4-4.8 2.3-8.1 2.3-6.3 0-11.6-4.1-13.5-9.8l-7.9 6.1C6.5 42.6 14.6 48 24 48z" />
        </svg>
        {busy ? 'opening google…' : 'continue with google'}
      </button>
      {error && <p className="mt-3 text-[14px] text-ink-2">{error}</p>}
    </div>
  )
}
