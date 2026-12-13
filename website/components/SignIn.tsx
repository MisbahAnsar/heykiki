'use client'

import { createContext, useCallback, useContext, useEffect, useId, useRef, useState, type ReactNode } from 'react'
import { SignOutButton } from '@/components/SignOut'
import { createClient } from '@/lib/supabase/client'
import { supabaseConfigured } from '@/lib/supabase/env'
import { GhostTile } from './GhostMark'
import { GoogleButton } from './GoogleButton'

type SignInApi = { open: boolean; error: boolean; show: (opts?: { error?: boolean }) => void; hide: () => void }

const SignInCtx = createContext<SignInApi | null>(null)

export function useSignIn(): SignInApi {
  const ctx = useContext(SignInCtx)
  if (!ctx) throw new Error('useSignIn must be used inside SignInProvider')
  return ctx
}

export function SignInProvider({ children }: { children: ReactNode }) {
  const [open, setOpen] = useState(false)
  const [error, setError] = useState(false)
  const show = useCallback((opts?: { error?: boolean }) => {
    setError(!!opts?.error)
    setOpen(true)
  }, [])
  const hide = useCallback(() => {
    setOpen(false)
    setError(false)
  }, [])

  useEffect(() => {
    const u = new URL(window.location.href)
    if (u.searchParams.get('signin') !== '1' && !u.searchParams.has('error')) return
    show({ error: u.searchParams.has('error') })
    u.searchParams.delete('signin')
    u.searchParams.delete('error')
    const qs = u.searchParams.toString()
    window.history.replaceState(null, '', `${u.pathname}${qs ? `?${qs}` : ''}${u.hash}`)
  }, [show])

  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') hide() }
    window.addEventListener('keydown', onKey)

    const html = document.documentElement
    const body = document.body
    const y = window.scrollY
    const prev = {
      htmlOverflow: html.style.overflow,
      bodyOverflow: body.style.overflow,
      position: body.style.position,
      top: body.style.top,
      width: body.style.width,
    }
    html.style.overflow = 'hidden'
    body.style.overflow = 'hidden'
    body.style.position = 'fixed'
    body.style.top = `-${y}px`
    body.style.width = '100%'
    return () => {
      window.removeEventListener('keydown', onKey)
      html.style.overflow = prev.htmlOverflow
      body.style.overflow = prev.bodyOverflow
      body.style.position = prev.position
      body.style.top = prev.top
      body.style.width = prev.width
      window.scrollTo(0, y)
    }
  }, [open, hide])

  return (
    <SignInCtx.Provider value={{ open, error, show, hide }}>
      {children}
      {open && <SignInModal error={error} onClose={hide} />}
    </SignInCtx.Provider>
  )
}

function SignInModal({ error, onClose }: { error: boolean; onClose: () => void }) {
  const titleId = useId()
  const panel = useRef<HTMLDivElement>(null)
  useEffect(() => { panel.current?.focus() }, [])
  return (
    <div className="fixed inset-0 z-[80] flex items-end justify-center overscroll-none p-3 sm:items-center sm:p-6">
      <button
        type="button"
        aria-label="Close sign in"
        className="absolute inset-0 bg-ink/20 backdrop-blur-[5px]"
        onClick={onClose}
      />
      <div
        ref={panel}
        tabIndex={-1}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        className="relative z-10 w-full max-w-[420px] rounded-[28px] bg-white p-7 shadow-[0_24px_60px_-24px_rgb(20_20_30/0.45)] outline-none sm:p-9"
      >
        <button
          type="button"
          onClick={onClose}
          className="absolute right-4 top-4 grid size-9 place-items-center rounded-full text-ink-3 transition hover:bg-wash hover:text-ink"
          aria-label="Close"
        >
          <svg viewBox="0 0 24 24" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
            <path d="M6 6l12 12M18 6L6 18" />
          </svg>
        </button>
        <GhostTile className="size-11" />
        <h2 id={titleId} className="mt-5 text-[32px] font-medium leading-[1.05] tracking-[-0.04em]">sign in.</h2>
        <p className="mt-3 text-[15.5px] leading-[1.55] text-ink-2">
          google only. you’ll land on your account — plan and website activity. the mac app uses a license key, not this google account.
        </p>
        {error && (
          <p className="mt-4 rounded-2xl bg-wash px-4 py-3 text-[14.5px] text-ink">sign-in didn’t finish. please try again.</p>
        )}
        <div className="mt-6">
          {supabaseConfigured ? <GoogleButton next="/account" className="w-full" /> : <p className="text-[15px] text-ink-2">sign-in isn’t set up on this server yet.</p>}
        </div>
        <p className="mt-5 text-[13px] leading-[1.55] text-ink-3">
          we keep your email, name and picture from google. <a href="/privacy" className="font-medium text-ink underline decoration-line underline-offset-4">privacy</a>
        </p>
      </div>
    </div>
  )
}

/** Nav control: opens the modal, or “account” once a session exists. */
export function SignInButton({ className }: { className?: string }) {
  const { show } = useSignIn()
  const [signedIn, setSignedIn] = useState(false)

  useEffect(() => {
    if (!supabaseConfigured) return
    let cancelled = false
    const supabase = createClient()
    supabase.auth.getSession().then(({ data }) => {
      if (!cancelled) setSignedIn(!!data.session)
    }).catch(() => {})
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      setSignedIn(!!session)
    })
    return () => {
      cancelled = true
      data.subscription.unsubscribe()
    }
  }, [])

  if (signedIn) {
    return (
      <>
        <a href="/account" data-track="nav:account" className={className}>account</a>
        <SignOutButton track="signout:nav" className={className}>sign out</SignOutButton>
      </>
    )
  }
  return (
    <button type="button" data-track="nav:signin" className={className} onClick={() => show()}>
      sign in
    </button>
  )
}
