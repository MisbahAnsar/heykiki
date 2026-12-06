'use client'

import { useEffect, useState } from 'react'
import { describe, flag, fmtAgo } from '@/lib/analytics/format'
import type { ActivityPage, ActivityRow } from '@/lib/analytics/types'
import { Empty, ErrorBox, Skeleton } from './ui'

export function who(r: Pick<ActivityRow, 'email' | 'user_id' | 'sid'>): string {
  return r.email ?? (r.user_id ? `user ${r.user_id.slice(0, 8)}` : `visitor ${r.sid.slice(0, 4)}`)
}

/** Recent activity, newest first, 25 at a time ("show older" pages with a keyset cursor). */
export function ActivityFeed({ range, refreshKey, onUser }: { range: string; refreshKey: number; onUser: (id: string) => void }) {
  const [rows, setRows] = useState<ActivityRow[]>([])
  const [next, setNext] = useState<number | null>(null)
  const [state, setState] = useState<'loading' | 'ready' | 'error'>('loading')
  const [more, setMore] = useState(false)

  const load = async (before: number | null, signal?: AbortSignal) => {
    const r = await fetch(`/api/analytics/activity?${range}&limit=25${before ? `&before=${before}` : ''}`, { cache: 'no-store', signal })
    if (!r.ok) throw new Error('failed')
    return (await r.json()) as ActivityPage
  }

  useEffect(() => {
    const ctl = new AbortController()
    setState('loading')
    load(null, ctl.signal).then((p) => { setRows(p.rows); setNext(p.next); setState('ready') }).catch(() => { if (!ctl.signal.aborted) setState('error') })
    return () => ctl.abort()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [range, refreshKey])

  if (state === 'loading') return <Skeleton rows={6} />
  if (state === 'error') return <ErrorBox title="couldn’t load activity">check your connection and try refreshing.</ErrorBox>
  if (rows.length === 0) return <Empty>no activity in this range.</Empty>
  return (
    <div>
      <ol className="divide-y divide-line/70">
        {rows.map((r) => (
          <li key={r.id} className="flex items-start gap-3 py-2.5 text-[13.5px]">
            <span className="mt-1.5 size-2 shrink-0 rounded-full" style={{ background: dot(r.type) }} aria-hidden="true" />
            <div className="min-w-0 flex-1">
              <p className="break-words text-ink">
                {r.user_id ? (
                  <button type="button" onClick={() => onUser(r.user_id as string)} className="cursor-pointer rounded font-medium underline decoration-line underline-offset-4 hover:decoration-ink">{who(r)}</button>
                ) : <span className="font-medium">{who(r)}</span>}{' '}
                <span className="text-ink-2">{describe(r)}</span>
              </p>
              <p className="mt-0.5 text-[12px] text-ink-3">
                <time dateTime={r.created_at} title={new Date(r.created_at).toLocaleString()}>{fmtAgo(r.created_at)}</time>
                {r.country && <> · {flag(r.country)} {r.country}</>}{r.device && <> · {r.device}</>}
              </p>
            </div>
          </li>
        ))}
      </ol>
      {next !== null && (
        <button
          type="button"
          disabled={more}
          onClick={() => { setMore(true); load(next).then((p) => { setRows((x) => [...x, ...p.rows]); setNext(p.next) }).catch(() => setState('error')).finally(() => setMore(false)) }}
          className="mt-3 inline-flex h-9 cursor-pointer items-center rounded-full bg-wash px-4 text-[13.5px] font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-60"
        >
          {more ? 'loading…' : 'show older'}
        </button>
      )}
    </div>
  )
}

export function dot(type: string): string {
  return ({ pageview: '#2f7bf2', click: '#ff7d1f', section: '#17b3a6', signin_start: '#8d5cf0', signin_complete: '#1fb866', signout: '#6b6b74', error: '#ff5c5c' } as Record<string, string>)[type] ?? '#b9b9b2'
}
