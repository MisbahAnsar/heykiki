import type { Metadata } from 'next'
import Link from 'next/link'
import { notFound } from 'next/navigation'
import { GhostTile } from '@/components/GhostMark'
import { Empty, ErrorBox, Table, Td } from '@/components/analytics/ui'
import { currentUserIsOwner } from '@/lib/analytics/auth'
import { countBuyers, previewBuyers, type Buyer, type BuyerPlan } from '@/lib/customers'
import { loadBuyers } from '@/lib/customers-load'
import { dodoKeyConfigured, dodoModeLabel } from '@/lib/discounts/client'
import { MISSING_KEY_MESSAGE } from '@/lib/discounts/errors'

export const metadata: Metadata = { title: 'Customers', robots: { index: false, follow: false, nocache: true }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

const STATUS: Record<string, string> = {
  active: 'Active',
  on_hold: 'On hold',
  paused: 'Paused',
  cancelled: 'Cancelled',
  failed: 'Failed',
  expired: 'Expired',
  past_due: 'Past due',
  pending: 'Pending',
}

function when(iso: string): string {
  const t = Date.parse(iso)
  if (!Number.isFinite(t)) return '—'
  return new Date(t).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
}

function planLabel(buyer: Buyer): string {
  if (buyer.plan === 'other') return 'Other'
  const name = buyer.plan === 'pro' ? 'Pro' : 'Basic'
  return buyer.trial ? `${name} · trial` : name
}

export default async function CustomersPage({ searchParams }: { searchParams: Promise<{ plan?: string }> }) {
  if (!(await currentUserIsOwner())) notFound()
  const query = await searchParams
  const filter = query.plan
  const plan: BuyerPlan | 'all' = filter === 'basic' || filter === 'pro' || filter === 'other' ? filter : 'all'
  const preview = process.env.NODE_ENV === 'development' && query.preview === '1'
  const configured = preview || dodoKeyConfigured()
  const mode = dodoModeLabel()
  const loaded = preview ? { ok: true as const, buyers: previewBuyers() } : configured ? await loadBuyers() : null
  const buyers = loaded && loaded.ok ? loaded.buyers : []
  const counts = countBuyers(buyers)
  const shown = plan === 'all' ? buyers : buyers.filter((b) => b.plan === plan)

  return (
    <div className="min-h-dvh bg-[#f6f6f4]">
      <header className="border-b border-[#e6e6e2] bg-white">
        <div className="mx-auto flex h-14 w-full max-w-[960px] items-center justify-between gap-3 px-6">
          <Link href="/" className="flex min-w-0 items-center gap-2.5 text-[15px] font-medium tracking-[-0.02em]" aria-label="HeyKiki home">
            <GhostTile className="size-8" />
            Customers
          </Link>
          <nav className="flex items-center gap-4 text-[13px] text-ink-2">
            <Link href="/admin/discounts" className="hover:text-ink">Discounts</Link>
            <span className="text-ink-3">{mode === 'LIVE' ? 'Live' : 'Test'}</span>
          </nav>
        </div>
      </header>

      <main id="main" className="mx-auto w-full max-w-[960px] px-6 py-8 pb-16">
        <h1 className="text-[28px] font-medium tracking-[-0.03em] text-ink">Who bought HeyKiki</h1>
        <p className="mt-1.5 max-w-[46rem] text-[14px] leading-[1.5] text-ink-3">
          Checkout emails from Dodo. A Google sign-in on the website is not a plan. Counts are people with an active subscription. Cancelled and expired rows stay in the list.
        </p>

        {!configured ? (
          <div className="mt-6">
            <ErrorBox title={MISSING_KEY_MESSAGE}>Set DODO_API_KEY on the server, then reload.</ErrorBox>
          </div>
        ) : loaded && !loaded.ok ? (
          <div className="mt-6">
            <ErrorBox title="Could not load customers">{loaded.error}</ErrorBox>
          </div>
        ) : (
          <>
            <div className="mt-6 grid grid-cols-3 divide-x divide-[#eee] overflow-hidden rounded-xl border border-[#e6e6e2] bg-white">
              <Count label="Basic" value={counts.basic} />
              <Count label="Pro" value={counts.pro} />
              <Count label="On trial" value={counts.trial} />
            </div>
            <p className="mt-2 text-[12.5px] text-ink-3">On trial is already included in Pro.</p>

            <div className="mt-6 flex gap-2 text-[13px]">
              <Filter href="/admin/customers" current={plan === 'all'}>All</Filter>
              <Filter href="/admin/customers?plan=basic" current={plan === 'basic'}>Basic</Filter>
              <Filter href="/admin/customers?plan=pro" current={plan === 'pro'}>Pro</Filter>
            </div>

            <section className="mt-3 rounded-xl border border-[#e6e6e2] bg-white px-3 py-1">
              {shown.length === 0 ? (
                <Empty>No subscriptions{plan === 'all' ? '' : ` on ${plan}`}.</Empty>
              ) : (
                <Table
                  caption="Customers and the plan they bought"
                  head={[{ label: 'Email' }, { label: 'Name' }, { label: 'Plan' }, { label: 'Product' }, { label: 'Status' }, { label: 'Since' }]}
                >
                  {shown.map((b) => (
                    <tr key={b.subscriptionId}>
                      <Td className="font-medium text-ink">{b.email || '—'}</Td>
                      <Td>{b.name || '—'}</Td>
                      <Td>{planLabel(b)}</Td>
                      <Td>{b.product}</Td>
                      <Td>{STATUS[b.status] ?? b.status}</Td>
                      <Td className="whitespace-nowrap text-ink-3">{when(b.createdAt)}</Td>
                    </tr>
                  ))}
                </Table>
              )}
            </section>
          </>
        )}
      </main>
    </div>
  )
}

function Count({ label, value }: { label: string; value: number }) {
  return (
    <div className="px-5 py-4">
      <p className="text-[12.5px] text-ink-3">{label}</p>
      <p className="mt-1 text-[28px] font-medium leading-none tracking-[-0.03em] text-ink tabular-nums">{value}</p>
    </div>
  )
}

function Filter({ href, current, children }: { href: string; current: boolean; children: string }) {
  return (
    <Link
      href={href}
      aria-current={current ? 'page' : undefined}
      className={`inline-flex h-8 items-center rounded-lg px-3 ${current ? 'bg-ink text-white' : 'border border-[#e0e0dc] bg-white text-ink'}`}
    >
      {children}
    </Link>
  )
}
