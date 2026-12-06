'use client'

import { useEffect, useState } from 'react'
import { describe, flag, fmtAgo, fmtInt } from '@/lib/analytics/format'
import type { TimelinePage, TimelineRow, UserRow, UsersPage } from '@/lib/analytics/types'
import { dot } from './ActivityFeed'
import { useApi } from './useApi'
import { Empty, ErrorBox, Pill, Skeleton, Table, Td } from './ui'

const PAGE = 15
const when = (iso: string) => new Date(iso).toLocaleString('en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })

export function UsersPanel({ selected, onSelect }: { selected: string | null; onSelect: (id: string | null) => void }) {
  const [q, setQ] = useState('')
  const [term, setTerm] = useState('')
  const [offset, setOffset] = useState(0)
  useEffect(() => { const t = window.setTimeout(() => { setTerm(q.trim()); setOffset(0) }, 300); return () => window.clearTimeout(t) }, [q])
  const list = useApi<UsersPage>(`/api/analytics/users?q=${encodeURIComponent(term)}&offset=${offset}&limit=${PAGE}`)

  return (
    <div className="grid grid-cols-1 gap-5 lg:grid-cols-[minmax(0,1.05fr)_minmax(0,1fr)]">
      <div className={`min-w-0 ${selected ? 'hidden lg:block' : ''}`}>
        <label className="block">
          <span className="sr-only">search signed-in users by e-mail, name or user id</span>
          <input
            type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="search e-mail, name or user id" maxLength={100}
            className="h-11 w-full cursor-text rounded-full border border-line bg-white px-5 text-[14.5px] text-ink outline-none transition placeholder:text-ink-3 focus:border-ink"
          />
        </label>
        <div className="mt-4">
          {list.loading && !list.data ? <Skeleton rows={7} /> : list.error ? (
            <ErrorBox title="couldn’t load users" onRetry={list.reload}>the users list failed to load.</ErrorBox>
          ) : list.data && list.data.rows.length === 0 ? (
            <Empty>{term ? 'no signed-in user matches that search.' : 'no signed-in user has been seen yet. once someone signs in with google and browses, they show up here.'}</Empty>
          ) : list.data && (
            <>
              <Table caption="Signed-in users" head={[{ label: 'user' }, { label: 'first seen' }, { label: 'last seen' }, { label: 'events', right: true }]}>
                {list.data.rows.map((u: UserRow) => (
                  <tr key={u.user_id} className={`cursor-pointer transition hover:bg-wash ${u.user_id === selected ? 'bg-sun/10' : ''}`} onClick={() => onSelect(u.user_id)}>
                    <Td className="max-w-[220px]">
                      <button type="button" onClick={() => onSelect(u.user_id)} aria-pressed={u.user_id === selected} className="block max-w-full cursor-pointer truncate rounded text-left font-medium text-ink underline decoration-line underline-offset-4 hover:decoration-ink">
                        {u.email ?? `user ${u.user_id.slice(0, 8)}`}
                      </button>
                      {u.name && <span className="block truncate text-[12px] text-ink-3">{u.name}</span>}
                    </Td>
                    <Td className="whitespace-nowrap text-ink-2">{when(u.first_seen)}</Td>
                    <Td className="whitespace-nowrap text-ink-2">{fmtAgo(u.last_seen)}</Td>
                    <Td right mono>{fmtInt(u.events)}</Td>
                  </tr>
                ))}
              </Table>
              <div className="mt-3 flex items-center justify-between text-[13px] text-ink-3">
                <span>{offset + 1}–{offset + list.data.rows.length} of {fmtInt(list.data.total)}</span>
                <span className="flex gap-2">
                  <button type="button" disabled={offset === 0} onClick={() => setOffset(Math.max(0, offset - PAGE))} className="h-9 cursor-pointer rounded-full bg-wash px-4 font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-40">previous</button>
                  <button type="button" disabled={offset + PAGE >= list.data.total} onClick={() => setOffset(offset + PAGE)} className="h-9 cursor-pointer rounded-full bg-wash px-4 font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-40">next</button>
                </span>
              </div>
            </>
          )}
        </div>
      </div>
      <div className={`min-w-0 ${selected ? '' : 'hidden lg:block'}`}>
        {selected ? <Timeline key={selected} id={selected} onBack={() => onSelect(null)} /> : <Empty>pick a user to see what they did, step by step.</Empty>}
      </div>
    </div>
  )
}

function Timeline({ id, onBack }: { id: string; onBack: () => void }) {
  const first = useApi<TimelinePage>(`/api/analytics/user?id=${id}&limit=40`)
  const [older, setOlder] = useState<TimelineRow[]>([])
  const [next, setNext] = useState<number | null | undefined>(undefined)
  const [busy, setBusy] = useState(false)
  const cursor = next === undefined ? first.data?.next ?? null : next
  const rows = [...(first.data?.rows ?? []), ...older]
  const u = first.data?.user

  return (
    <div className="rounded-[22px] border border-line bg-white p-5">
      <button type="button" onClick={onBack} className="mb-3 cursor-pointer rounded text-[13px] font-medium text-ink-3 underline decoration-line underline-offset-4 hover:text-ink lg:hidden">← all users</button>
      {first.loading ? <Skeleton rows={8} /> : first.error || !first.data ? (
        <ErrorBox title="couldn’t load this timeline" onRetry={first.reload}>try again in a moment.</ErrorBox>
      ) : (
        <>
          <h3 className="break-all text-[17px] font-semibold tracking-[-0.01em] text-ink">{u?.email ?? `user ${id.slice(0, 8)}`}</h3>
          {u && (
            <p className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-[13px] text-ink-3">
              {u.plan && <Pill tone={u.plan === 'pro' ? 'sun' : 'wash'}>{u.plan}</Pill>}
              <span>first seen {when(u.first_seen)}</span><span>last seen {fmtAgo(u.last_seen)}</span><span>{fmtInt(u.events)} events · {fmtInt(u.sessions)} visits</span>
            </p>
          )}
          {rows.length === 0 ? <div className="mt-4"><Empty>nothing recorded for this user yet.</Empty></div> : (
            <ol className="mt-4 space-y-0">
              {rows.map((r) => (
                <li key={r.id} className={`relative flex gap-3 border-l border-line pb-4 pl-4 text-[13.5px] ${r.signed_in ? '' : 'opacity-70'}`}>
                  <span className="absolute -left-[5px] top-1.5 size-2.5 rounded-full ring-2 ring-white" style={{ background: dot(r.type) }} aria-hidden="true" />
                  <div className="min-w-0">
                    <p className="break-words text-ink">{describe(r)}</p>
                    <p className="mt-0.5 text-[12px] text-ink-3">
                      <time dateTime={r.created_at}>{when(r.created_at)}</time>{r.country && <> · {flag(r.country)}</>}
                      {!r.signed_in && <> · before signing in</>}
                    </p>
                  </div>
                </li>
              ))}
            </ol>
          )}
          {cursor !== null && (
            <button
              type="button" disabled={busy}
              onClick={async () => {
                setBusy(true)
                try {
                  const r = await fetch(`/api/analytics/user?id=${id}&limit=40&before=${cursor}`, { cache: 'no-store' })
                  if (!r.ok) throw new Error('failed')
                  const p = (await r.json()) as TimelinePage
                  setOlder((o) => [...o, ...p.rows]); setNext(p.next)
                } catch { /* keep what we have; the button stays so they can retry */ } finally { setBusy(false) }
              }}
              className="inline-flex h-9 cursor-pointer items-center rounded-full bg-wash px-4 text-[13.5px] font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-60"
            >
              {busy ? 'loading…' : 'show older'}
            </button>
          )}
          <p className="mt-4 text-[12px] leading-[1.5] text-ink-3">dimmed rows happened in the same browser visit before they signed in.</p>
        </>
      )}
    </div>
  )
}
