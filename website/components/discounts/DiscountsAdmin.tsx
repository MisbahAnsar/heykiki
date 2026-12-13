'use client'

import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react'
import Link from 'next/link'
import { GhostTile } from '../GhostMark'
import { ErrorBox, Panel, Pill, Skeleton, Table, Td } from '../analytics/ui'
import { formatDiscountAmount, isUnlimitedHundredPercent } from '@/lib/discounts/amount'
import { MISSING_KEY_MESSAGE } from '@/lib/discounts/errors'
import { labelDiscountProducts, type DiscountPlanOption } from '@/lib/plan'

type Discount = {
  discount_id: string
  name: string | null
  code: string
  type: 'percentage' | 'flat' | string
  amount: number
  times_used: number
  usage_limit: number | null
  per_customer_usage_limit: number | null
  subscription_cycles: number | null
  expires_at: string | null
  restricted_to: string[]
  currency_options?: { currency: string; is_default?: boolean; max_amount_possible?: number | null }[] | null
}

type FormState = {
  name: string
  code: string
  type: 'percentage' | 'flat'
  amount: string
  expires_at: string
  usage_limit: string
  per_customer_usage_limit: string
  subscription_cycles: string
  restricted_to: string[]
}

const emptyForm = (productId: string): FormState => ({
  name: '',
  code: '',
  type: 'percentage',
  amount: '',
  expires_at: '',
  usage_limit: '',
  per_customer_usage_limit: '',
  subscription_cycles: '',
  restricted_to: [productId],
})

const field = 'h-10 w-full rounded-full border border-line bg-white px-3.5 text-[14px] text-ink outline-none focus:border-ink'
const labelCls = 'grid gap-1.5 text-[13px] font-medium text-ink-2'
const hintCls = 'font-normal leading-[1.45] text-ink-3'

function Field({
  label,
  hint,
  children,
}: {
  label: ReactNode
  hint: string
  children: ReactNode
}) {
  return (
    <label className={labelCls}>
      {label}
      {children}
      <span className={hintCls}>{hint}</span>
    </label>
  )
}

function ymdInDays(days: number) {
  const d = new Date()
  d.setDate(d.getDate() + days)
  return d.toISOString().slice(0, 10)
}

function fmtWhen(iso: string | null) {
  if (!iso) return 'none'
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return iso
  return d.toLocaleString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
}

function CopyButton({ value, label = 'Copy' }: { value: string; label?: string }) {
  const [copied, setCopied] = useState(false)
  return (
    <button
      type="button"
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(value)
          setCopied(true)
          window.setTimeout(() => setCopied(false), 2000)
        } catch { /* clipboard blocked */ }
      }}
      className="inline-flex h-9 items-center rounded-full bg-ink px-3.5 text-[13px] font-medium text-white transition hover:bg-black"
    >
      {copied ? 'Copied' : label}
    </button>
  )
}

export function DiscountsAdmin({ configured, mode, plans, defaultProductId }: {
  configured: boolean
  mode: 'TEST' | 'LIVE'
  plans: DiscountPlanOption[]
  defaultProductId: string
}) {
  const [form, setForm] = useState<FormState>(() => emptyForm(defaultProductId))
  const [items, setItems] = useState<Discount[] | null>(null)
  const [listError, setListError] = useState<string | null>(null)
  const [formError, setFormError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)
  const [created, setCreated] = useState<Discount | null>(null)
  const [confirmId, setConfirmId] = useState<string | null>(null)
  const [busyId, setBusyId] = useState<string | null>(null)

  const set = (k: keyof FormState, v: string) => setForm((f) => ({ ...f, [k]: v }))

  const load = useCallback(async () => {
    if (!configured) return
    setListError(null)
    try {
      const r = await fetch('/api/admin/discounts', { cache: 'no-store', credentials: 'same-origin' })
      if (r.status === 404) { setListError('not found'); return }
      const data = await r.json().catch(() => null)
      if (!r.ok) { setListError(typeof data?.error === 'string' ? data.error : 'could not load discounts'); return }
      setItems(Array.isArray(data?.items) ? data.items : [])
    } catch {
      setListError('could not load discounts')
    }
  }, [configured])

  useEffect(() => { void load() }, [load])

  const warn100 = isUnlimitedHundredPercent(form.type, form.amount, form.usage_limit)

  async function onCreate(e: FormEvent) {
    e.preventDefault()
    if (!configured || saving) return
    if (form.restricted_to.length === 0) {
      setFormError('pick at least one plan')
      return
    }
    setSaving(true)
    setFormError(null)
    setCreated(null)
    try {
      const r = await fetch('/api/admin/discounts', {
        method: 'POST',
        credentials: 'same-origin',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          name: form.name,
          code: form.code,
          type: form.type,
          amount: form.amount,
          expires_at: form.expires_at,
          usage_limit: form.usage_limit,
          per_customer_usage_limit: form.per_customer_usage_limit,
          subscription_cycles: form.subscription_cycles,
          restricted_to: form.restricted_to,
        }),
      })
      const data = await r.json().catch(() => null)
      if (!r.ok) {
        setFormError(typeof data?.error === 'string' ? data.error : 'create failed')
        return
      }
      setCreated(data as Discount)
      setForm(emptyForm(defaultProductId))
      await load()
    } catch {
      setFormError('create failed')
    } finally {
      setSaving(false)
    }
  }

  async function onDelete(d: Discount) {
    if (busyId) return
    setBusyId(d.discount_id)
    setFormError(null)
    try {
      const r = await fetch(`/api/admin/discounts/${encodeURIComponent(d.discount_id)}`, {
        method: 'DELETE',
        credentials: 'same-origin',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ code: d.code }),
      })
      const data = await r.json().catch(() => null)
      if (!r.ok) {
        setFormError(typeof data?.error === 'string' ? data.error : 'delete failed')
        return
      }
      setConfirmId(null)
      if (created?.discount_id === d.discount_id) setCreated(null)
      await load()
    } catch {
      setFormError('delete failed')
    } finally {
      setBusyId(null)
    }
  }

  return (
    <div className="min-h-dvh bg-[#fbfbf9]">
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center justify-between gap-3">
          <Link href="/" className="flex min-w-0 items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]" aria-label="HeyKiki home">
            <GhostTile className="size-8" />heykiki <span className="hidden font-normal text-ink-3 min-[420px]:inline">discounts</span>
          </Link>
          <div className="flex items-center gap-4">
            <Link href="/admin/customers" className="text-[13px] text-ink-2 hover:text-ink">Customers</Link>
            <Pill tone={mode === 'LIVE' ? 'coral' : 'sun'}>{mode} mode</Pill>
          </div>
        </div>
      </header>

      <main id="main" className="wrap grid gap-5 py-6 pb-16 sm:py-8">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h1 className="text-[clamp(28px,4vw,40px)] font-medium leading-[1.05] tracking-[-0.04em]">Discounts</h1>
            <p className="mt-1.5 text-[13.5px] text-ink-3">Create and delete Dodo Payments codes. This page is not linked from the site.</p>
          </div>
          <p className={`rounded-full px-3 py-1 text-[12.5px] font-semibold ${mode === 'LIVE' ? 'bg-coral/15 text-[#b02a2a]' : 'bg-sun/15 text-[#b3510a]'}`}>
            {mode === 'LIVE' ? 'LIVE — real charges' : 'TEST — test.dodopayments.com'}
          </p>
        </div>

        {!configured ? (
          <ErrorBox title={MISSING_KEY_MESSAGE}>Set <code className="rounded bg-white px-1.5 py-0.5 font-mono text-[12.5px]">DODO_API_KEY</code> in the server environment, then redeploy. Creates are disabled until it is set.</ErrorBox>
        ) : (
          <>
            {formError && <ErrorBox title="Dodo error">{formError}</ErrorBox>}

            {created && (
              <Panel title="Created" hint="Copy the code now. Dodo does not document a checkout URL query that pre-applies a discount.">
                <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
                  <code className="min-w-0 flex-1 break-all rounded-xl bg-wash px-4 py-3 font-mono text-[15px] text-ink">{created.code}</code>
                  <CopyButton value={created.code} label="Copy code" />
                </div>
                <p className="mt-2 text-[13px] text-ink-3">{formatDiscountAmount(created)} · {created.name || 'unnamed'} · {labelDiscountProducts(created.restricted_to)}</p>
              </Panel>
            )}

            <Panel
              title="Create a code"
              hint="People type the code at Dodo checkout. Each field below is only for this code — pick the plan it should work on, then create."
              action={
                <button
                  type="button"
                  onClick={() => setForm({
                    name: 'Quick test',
                    code: '',
                    type: 'percentage',
                    amount: '100',
                    expires_at: ymdInDays(7),
                    usage_limit: '1',
                    per_customer_usage_limit: '1',
                    subscription_cycles: '',
                    restricted_to: [defaultProductId],
                  })}
                  className="inline-flex h-9 items-center rounded-full bg-wash px-3.5 text-[13px] font-medium text-ink transition hover:bg-line"
                >
                  Quick test code
                </button>
              }
            >
              <form onSubmit={onCreate} className="grid gap-4">
                {warn100 && (
                  <p role="alert" className="rounded-2xl border border-coral/30 bg-[#fff5f4] px-4 py-3 text-[13.5px] leading-[1.5] text-[#b02a2a]">
                    This is 100% off with no usage limit. Anyone with the code can redeem it without a cap.
                  </p>
                )}
                <div className="grid gap-4 sm:grid-cols-2">
                  <Field label="Name" hint="A note for you in this list (for example “launch week”). Shoppers never type this.">
                    <input className={field} value={form.name} onChange={(e) => set('name', e.target.value)} required maxLength={80} name="name" placeholder="launch week" />
                  </Field>
                  <Field label="Code" hint="What people type at checkout. 3–16 letters or numbers. Leave blank and Dodo will invent one you can copy after create.">
                    <input className={`${field} uppercase`} value={form.code} onChange={(e) => set('code', e.target.value.toUpperCase())} maxLength={16} name="code" autoCapitalize="characters" placeholder="HEYKIKI20" />
                  </Field>
                  <Field label="Type" hint="Percentage takes off a share of the price. Flat takes off a set dollar amount, in USD.">
                    <select className={field} value={form.type} onChange={(e) => set('type', e.target.value === 'flat' ? 'flat' : 'percentage')} name="type">
                      <option value="percentage">Percentage off</option>
                      <option value="flat">Flat amount (USD)</option>
                    </select>
                  </Field>
                  <Field
                    label={form.type === 'percentage' ? 'Amount (percent)' : 'Amount (dollars)'}
                    hint={form.type === 'percentage'
                      ? '20 means 20% off. 100 means the checkout is free. Don’t put 100 unless you also set a usage limit.'
                      : '5 means $5 off the price. Use a number, not a $ sign.'}
                  >
                    <input className={field} type="number" min="0.01" max={form.type === 'percentage' ? '100' : undefined} step="any" value={form.amount} onChange={(e) => set('amount', e.target.value)} required name="amount" placeholder={form.type === 'percentage' ? '20' : '5'} />
                  </Field>
                  <Field label="Expiry date" hint="Last day the code still works. Leave blank if it should not expire.">
                    <input className={field} type="date" value={form.expires_at} onChange={(e) => set('expires_at', e.target.value)} name="expires_at" />
                  </Field>
                  <Field label="Usage limit" hint="How many times this code can be used in total, across everyone. 10 means ten checkouts, then it stops. Leave blank for no cap.">
                    <input className={field} type="number" min={1} step={1} value={form.usage_limit} onChange={(e) => set('usage_limit', e.target.value)} name="usage_limit" placeholder="10" />
                  </Field>
                  <Field label="Per-customer usage limit" hint="How many times one person can reuse the code. Use 1 so each email only gets it once. Cannot be higher than the usage limit. Leave blank for no per-person cap.">
                    <input className={field} type="number" min={1} step={1} value={form.per_customer_usage_limit} onChange={(e) => set('per_customer_usage_limit', e.target.value)} name="per_customer_usage_limit" placeholder="1" />
                  </Field>
                  <Field label="Subscription cycle limit" hint="How many bills the discount lasts. 1 = first month or year only. Leave blank to keep discounting every renewal until the code expires or runs out.">
                    <input className={field} type="number" min={1} step={1} value={form.subscription_cycles} onChange={(e) => set('subscription_cycles', e.target.value)} name="subscription_cycles" placeholder="1" />
                  </Field>
                  <fieldset className="sm:col-span-2">
                    <legend className="text-[13px] font-medium text-ink-2">Applies to</legend>
                    <p className={`mt-1 ${hintCls}`}>Tick the plan(s) this code should work on. A Basic-only code will not apply on Pro checkout, and the other way around. Use All / Basic / Pro to fill the boxes quickly.</p>
                    <div className="mt-2.5 flex flex-wrap gap-1.5">
                      <button type="button" onClick={() => setForm((f) => ({ ...f, restricted_to: plans.map((p) => p.productId) }))} className="inline-flex h-8 items-center rounded-full bg-wash px-3 text-[12.5px] font-medium text-ink hover:bg-line">
                        All plans
                      </button>
                      <button type="button" onClick={() => setForm((f) => ({ ...f, restricted_to: plans.filter((p) => p.key.startsWith('basic')).map((p) => p.productId) }))} className="inline-flex h-8 items-center rounded-full bg-wash px-3 text-[12.5px] font-medium text-ink hover:bg-line">
                        Basic
                      </button>
                      <button type="button" onClick={() => setForm((f) => ({ ...f, restricted_to: plans.filter((p) => p.key.startsWith('pro')).map((p) => p.productId) }))} className="inline-flex h-8 items-center rounded-full bg-wash px-3 text-[12.5px] font-medium text-ink hover:bg-line">
                        Pro
                      </button>
                    </div>
                    <div className="mt-3 grid gap-2 sm:grid-cols-2">
                      {plans.map((p) => {
                        const on = form.restricted_to.includes(p.productId)
                        return (
                          <label
                            key={p.key}
                            className={`flex cursor-pointer items-center justify-between gap-3 rounded-2xl border px-3.5 py-3 text-[14px] ${on ? 'border-ink bg-wash' : 'border-line bg-white'}`}
                          >
                            <span>
                              <span className="block font-medium text-ink">{p.label}</span>
                              <span className="mt-0.5 block text-[12.5px] text-ink-3">{p.price}</span>
                            </span>
                            <input
                              type="checkbox"
                              className="size-4 accent-ink"
                              name="restricted_to"
                              value={p.productId}
                              checked={on}
                              onChange={() => {
                                setForm((f) => {
                                  const has = f.restricted_to.includes(p.productId)
                                  const next = has
                                    ? f.restricted_to.filter((id) => id !== p.productId)
                                    : [...f.restricted_to, p.productId]
                                  return { ...f, restricted_to: next }
                                })
                              }}
                            />
                          </label>
                        )
                      })}
                    </div>
                    {form.restricted_to.length === 0 && (
                      <p className="mt-2 text-[12.5px] text-coral">Pick at least one plan.</p>
                    )}
                  </fieldset>
                </div>
                <div className="flex justify-end">
                  <button type="submit" disabled={saving || form.restricted_to.length === 0} className="inline-flex h-10 items-center rounded-full bg-ink px-5 text-[14px] font-medium text-white transition hover:bg-black disabled:opacity-60">
                    {saving ? 'Creating…' : 'Create discount'}
                  </button>
                </div>
              </form>
            </Panel>

            <Panel title="Existing discounts" hint="Active (not deleted) codes from Dodo, newest pages first.">
              {listError ? (
                <ErrorBox title="Could not list discounts" onRetry={() => { void load() }}>{listError}</ErrorBox>
              ) : items === null ? (
                <Skeleton rows={6} />
              ) : items.length === 0 ? (
                <p className="rounded-2xl bg-wash px-4 py-6 text-center text-[13.5px] text-ink-3">no discounts yet.</p>
              ) : (
                <Table
                  caption="Discount codes"
                  head={[
                    { label: 'Code' },
                    { label: 'Type' },
                    { label: 'Amount' },
                    { label: 'Used' },
                    { label: 'Limits' },
                    { label: 'Expiry' },
                    { label: 'Products' },
                    { label: '' },
                  ]}
                >
                  {items.map((d) => (
                    <tr key={d.discount_id}>
                      <Td mono>
                        <div className="flex items-center gap-2">
                          <span>{d.code}</span>
                          <CopyButton value={d.code} label="Copy" />
                        </div>
                        {d.name && <p className="mt-1 font-sans text-[12px] text-ink-3">{d.name}</p>}
                      </Td>
                      <Td>{d.type}</Td>
                      <Td mono>{formatDiscountAmount(d)}</Td>
                      <Td mono>{d.times_used}</Td>
                      <Td>
                        <p>total {d.usage_limit ?? '∞'}</p>
                        <p className="text-[12px] text-ink-3">per customer {d.per_customer_usage_limit ?? '∞'}{d.subscription_cycles != null ? ` · ${d.subscription_cycles} cycles` : ''}</p>
                      </Td>
                      <Td>{fmtWhen(d.expires_at)}</Td>
                      <Td className="max-w-[220px] text-[12.5px]">{labelDiscountProducts(d.restricted_to)}</Td>
                      <Td>
                        {confirmId === d.discount_id ? (
                          <div className="flex flex-wrap gap-1.5">
                            <button type="button" disabled={busyId === d.discount_id} onClick={() => { void onDelete(d) }} className="inline-flex h-8 items-center rounded-full bg-coral px-3 text-[12.5px] font-medium text-white disabled:opacity-60">
                              {busyId === d.discount_id ? 'Deleting…' : 'Confirm'}
                            </button>
                            <button type="button" onClick={() => setConfirmId(null)} className="inline-flex h-8 items-center rounded-full bg-wash px-3 text-[12.5px] font-medium text-ink">Cancel</button>
                          </div>
                        ) : (
                          <button type="button" onClick={() => setConfirmId(d.discount_id)} className="inline-flex h-8 items-center rounded-full bg-wash px-3 text-[12.5px] font-medium text-ink hover:bg-line">Delete</button>
                        )}
                      </Td>
                    </tr>
                  ))}
                </Table>
              )}
            </Panel>
          </>
        )}
      </main>
    </div>
  )
}
