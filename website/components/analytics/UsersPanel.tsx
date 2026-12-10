'use client'

import { useEffect, useState } from 'react'
import { describe, flag, fmtAgo, fmtInt } from '@/lib/analytics/format'
import type { TimelinePage, TimelineRow, UserRow, UsersPage } from '@/lib/analytics/types'
import { dot } from './ActivityFeed'
import { useApi } from './useApi'
import { Empty, ErrorBox, Pill, Skeleton, Table, Td } from './ui'

const PAGE = 15
const when = (iso: string) => new Date(iso).toLocaleString('en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })
const planTone = (plan: string | null): 'sun' | 'sky' | 'wash' => plan === 'pro' ? 'sun' : plan === 'basic' ? 'sky' : 'wash'

export function UsersPanel({ selected, onSelect }: { selected: string | null; onSelect: (id: string | null) => void }) {
  const [q, setQ] = useState('')
  const [term, setTerm] = useState('')
  const [offset, setOffset] = useState(0)
  useEffect(() => { const t = window.setTimeout(() => { setTerm(q.trim()); setOffset(0) }, 300); return () => window.clearTimeout(t) }, [q])
  const list = useApi<UsersPage>(`/api/analytics/users?q=${encodeURIComponent(term)}&offset=${offset}&limit=${PAGE}`)

  return (
    <div className="grid grid-cols-1 gap-5 lg:grid-cols-[minmax(0,1.1fr)_minmax(0,0.9fr)]">
      <section className={`min-w-0 rounded-2xl border border-line bg-white p-5 shadow-[0_1px_0_rgb(0_0_0/0.02)] ${selected ? 'hidden lg:block' : ''}`} aria-label="Signed-in users">
        <div className="mb-4 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <h2 className="text-[13px] font-semibold uppercase tracking-[0.04em] text-ink-3">Directory</h2>
          {list.data && <p className="text-[12.5px] text-ink-3">{fmtInt(list.data.total)} accounts</p>}
        </div>
        <label className="block">
          <span className="sr-only">Search signed-in users by email, name or user id</span>
          <input
            type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Search email, name or user id" maxLength={100}
            className="h-10 w-full cursor-text rounded-lg border border-line bg-wash px-3.5 text-[14px] text-ink outline-none transition placeholder:text-ink-3 focus:border-ink focus:bg-white"
          />
        </label>
        <div className="mt-4">
          {list.loading && !list.data ? <Skeleton rows={7} /> : list.error ? (
            <ErrorBox title="Couldn’t load users" onRetry={list.reload}>The users list failed to load.</ErrorBox>
          ) : list.data && list.data.rows.length === 0 ? (
            <Empty>{term ? 'No signed-in user matches that search.' : 'No signed-in user has been seen yet. Once someone signs in with Google and browses, they show up here.'}</Empty>
          ) : list.data && (
            <>
              <Table caption="Signed-in users" head={[{ label: 'User' }, { label: 'Plan' }, { label: 'Last seen' }, { label: 'Sessions', right: true }, { label: 'Events', right: true }]}>
                {list.data.rows.map((u: UserRow) => (
                  <tr key={u.user_id} className={`cursor-pointer transition hover:bg-wash ${u.user_id === selected ? 'bg-sun/10' : ''}`} onClick={() => onSelect(u.user_id)}>
                    <Td className="max-w-[240px]">
                      <button type="button" onClick={() => onSelect(u.user_id)} aria-pressed={u.user_id === selected} className="block max-w-full cursor-pointer truncate rounded text-left font-medium text-ink underline decoration-line underline-offset-4 hover:decoration-ink">
                        {u.email ?? `user ${u.user_id.slice(0, 8)}`}
                      </button>
                      {u.name && <span className="block truncate text-[12px] text-ink-3">{u.name}</span>}
                    </Td>
                    <Td>{u.plan ? <Pill tone={planTone(u.plan)}>{u.plan}</Pill> : <span className="text-ink-3">–</span>}</Td>
                    <Td className="whitespace-nowrap text-ink-2" title={when(u.last_seen)}>{fmtAgo(u.last_seen)}</Td>
                    <Td right mono>{fmtInt(u.sessions)}</Td>
                    <Td right mono>{fmtInt(u.events)}</Td>
                  </tr>
                ))}
              </Table>
              <div className="mt-3 flex items-center justify-between text-[13px] text-ink-3">
                <span>{offset + 1}–{offset + list.data.rows.length} of {fmtInt(list.data.total)}</span>
                <span className="flex gap-2">
                  <button type="button" disabled={offset === 0} onClick={() => setOffset(Math.max(0, offset - PAGE))} className="h-8 cursor-pointer rounded-lg bg-wash px-3 font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-40">Previous</button>
                  <button type="button" disabled={offset + PAGE >= list.data.total} onClick={() => setOffset(offset + PAGE)} className="h-8 cursor-pointer rounded-lg bg-wash px-3 font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-40">Next</button>
                </span>
              </div>
            </>
          )}
        </div>
      </section>
      <div className={`min-w-0 ${selected ? '' : 'hidden lg:block'}`}>
        {selected ? <Timeline key={selected} id={selected} onBack={() => onSelect(null)} /> : <div className="rounded-2xl border border-dashed border-line bg-white/60 p-8"><Empty>Select a user to see their timeline.</Empty></div>}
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
    <div className="rounded-2xl border border-line bg-white p-5 shadow-[0_1px_0_rgb(0_0_0/0.02)]">
      <button type="button" onClick={onBack} className="mb-3 cursor-pointer rounded text-[13px] font-medium text-ink-3 underline decoration-line underline-offset-4 hover:text-ink lg:hidden">← All users</button>
      {first.loading ? <Skeleton rows={8} /> : first.error || !first.data ? (
        <ErrorBox title="Couldn’t load this timeline" onRetry={first.reload}>Try again in a moment.</ErrorBox>
      ) : (
        <>
          <p className="text-[13px] font-semibold uppercase tracking-[0.04em] text-ink-3">Timeline</p>
          <h3 className="mt-1 break-all text-[17px] font-semibold tracking-[-0.01em] text-ink">{u?.email ?? `user ${id.slice(0, 8)}`}</h3>
          {u && (
            <p className="mt-1.5 flex flex-wrap items-center gap-x-3 gap-y-1 text-[13px] text-ink-3">
              {u.plan && <Pill tone={planTone(u.plan)}>{u.plan}</Pill>}
              <span>First seen {when(u.first_seen)}</span>
              <span>Last seen {fmtAgo(u.last_seen)}</span>
              <span>{fmtInt(u.events)} events · {fmtInt(u.sessions)} sessions</span>
            </p>
          )}
          {rows.length === 0 ? <div className="mt-4"><Empty>Nothing recorded for this user yet.</Empty></div> : (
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
              className="inline-flex h-9 cursor-pointer items-center rounded-lg bg-wash px-4 text-[13.5px] font-medium text-ink transition hover:bg-[#ededea] disabled:cursor-not-allowed disabled:opacity-60"
            >
              {busy ? 'Loading…' : 'Show older'}
            </button>
          )}
          <p className="mt-4 text-[12px] leading-[1.5] text-ink-3">Dimmed rows happened in the same browser visit before they signed in.</p>
        </>
      )}
    </div>
  )
}
