'use client'

import { useEffect, useState, type ReactNode } from 'react'
import { IconArrow, IconBell, IconCheck, IconGrid, IconHand, IconKey, IconLaptop, IconSparkle } from '../Icons'
import { describe, flag, fmtAgo } from '@/lib/analytics/format'
import type { ActivityPage, ActivityRow } from '@/lib/analytics/types'
import { Empty, ErrorBox, Pill, Skeleton, Table, Td } from './ui'

export function who(r: Pick<ActivityRow, 'email' | 'user_id' | 'sid'>): string {
  return r.email ?? (r.user_id ? `user ${r.user_id.slice(0, 8)}` : `visitor ${r.sid.slice(0, 4)}`)
}

const TYPE_TONE: Record<string, 'sky' | 'sun' | 'leaf' | 'grape' | 'coral' | 'wash'> = {
  pageview: 'sky',
  click: 'sun',
  section: 'leaf',
  signin_start: 'grape',
  signin_complete: 'leaf',
  signout: 'wash',
  error: 'coral',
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
  if (state === 'error') return <ErrorBox title="Couldn’t load activity">Check your connection and try refreshing.</ErrorBox>
  if (rows.length === 0) return <Empty>No activity in this range.</Empty>
  return (
    <div>
      <Table caption="Recent activity" className="min-w-0" head={[{ label: 'When' }, { label: 'Type' }, { label: 'Who' }, { label: 'Event' }, { label: 'Where' }]}>
        {rows.map((r) => (
          <tr key={r.id}>
            <Td className="whitespace-nowrap text-ink-3">
              <time dateTime={r.created_at} title={new Date(r.created_at).toLocaleString()}>{fmtAgo(r.created_at)}</time>
            </Td>
            <Td>
              <span className="inline-flex items-center gap-1.5">
                <EventIcon type={r.type} />
                <Pill tone={TYPE_TONE[r.type] ?? 'wash'}>{r.type.replace(/_/g, ' ')}</Pill>
              </span>
            </Td>
            <Td className="max-w-[180px] truncate">
              {r.user_id ? (
                <button type="button" onClick={() => onUser(r.user_id as string)} className="cursor-pointer rounded font-medium underline decoration-line underline-offset-4 hover:decoration-ink">{who(r)}</button>
              ) : <span className="text-ink-2">{who(r)}</span>}
            </Td>
            <Td className="max-w-[360px] break-words text-ink-2">{describe(r)}</Td>
            <Td className="whitespace-nowrap text-ink-3">
              {r.country && <>{flag(r.country)} {r.country}</>}
              {r.device && <>{r.country ? ' · ' : ''}{r.device}</>}
              {!r.country && !r.device && '–'}
            </Td>
          </tr>
        ))}
      </Table>
      {next !== null && (
        <button
          type="button"
          disabled={more}
          onClick={() => { setMore(true); load(next).then((p) => { setRows((x) => [...x, ...p.rows]); setNext(p.next) }).catch(() => setState('error')).finally(() => setMore(false)) }}
          className="mt-3 inline-flex h-9 cursor-pointer items-center rounded-lg bg-wash px-4 text-[13.5px] font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-60"
        >
          {more ? 'Loading…' : 'Show older'}
        </button>
      )}
    </div>
  )
}

const EVENT_ICONS: Record<string, (p: { className?: string }) => ReactNode> = {
  pageview: IconLaptop,
  click: IconHand,
  section: IconGrid,
  signin_start: IconKey,
  signin_complete: IconCheck,
  signout: IconArrow,
  error: IconBell,
}

export function EventIcon({ type, className = 'size-3.5 shrink-0 text-ink-2' }: { type: string; className?: string }) {
  const Icon = EVENT_ICONS[type] ?? IconSparkle
  return <Icon className={className} />
}
