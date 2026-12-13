// Who bought Basic or Pro. Dodo subscriptions are the record: the checkout email, the product, and the status.
// Website Google accounts are separate and are not this list.
import { planFromRecords } from './license-plan.ts'
import { DISCOUNT_PLAN_OPTIONS, PRODUCT_IDS } from './plan.ts'

export type BuyerPlan = 'basic' | 'pro' | 'other'

export type Buyer = {
  email: string
  name: string
  plan: BuyerPlan
  product: string
  status: string
  trial: boolean
  createdAt: string
  subscriptionId: string
}

const text = (v: unknown) => (typeof v === 'string' && v.trim() ? v.trim() : '')

const PRODUCT_LABEL = new Map(DISCOUNT_PLAN_OPTIONS.map((p) => [p.productId, p.label]))

export function buyerFromSubscription(raw: unknown, now = new Date()): Buyer | null {
  if (!raw || typeof raw !== 'object') return null
  const row = raw as Record<string, unknown>
  const subscriptionId = text(row.subscription_id)
  if (!subscriptionId) return null
  const customer = row.customer && typeof row.customer === 'object' ? row.customer as Record<string, unknown> : null
  const productId = text(row.product_id)
  const createdAt = text(row.created_at)
  const found = planFromRecords(
    { product_id: productId, created_at: createdAt },
    { product_id: productId, created_at: createdAt, trial_period_days: row.trial_period_days, metadata: row.metadata },
    now,
  )
  return {
    email: text(customer?.email).toLowerCase(),
    name: text(customer?.name),
    plan: found?.plan ?? 'other',
    product: PRODUCT_LABEL.get(productId) || text(row.product_name) || productId || 'Unknown product',
    status: text(row.status) || 'unknown',
    trial: found?.trial ?? false,
    createdAt,
    subscriptionId,
  }
}

export type BuyerCounts = { basic: number; pro: number; trial: number }

/** Filled rows for local layout checks. Not used in production. */
export function previewBuyers(now = new Date()): Buyer[] {
  const rows = [
    { subscription_id: 'sub_pro', status: 'active', created_at: '2026-12-01T00:00:00Z', product_id: PRODUCT_IDS.proMonthly, trial_period_days: 0, customer: { email: 'pro@example.com', name: 'Pro Person' } },
    { subscription_id: 'sub_trial', status: 'active', created_at: new Date(now.getTime() - 2 * 86_400_000).toISOString(), product_id: PRODUCT_IDS.proMonthly, trial_period_days: 7, customer: { email: 'trial@example.com', name: 'Trial Person' } },
    { subscription_id: 'sub_basic', status: 'active', created_at: '2026-11-20T00:00:00Z', product_id: PRODUCT_IDS.basicYearly, customer: { email: 'basic@example.com', name: 'Basic Person' } },
    { subscription_id: 'sub_old', status: 'cancelled', created_at: '2026-10-02T00:00:00Z', product_id: PRODUCT_IDS.proMonthly, customer: { email: 'old@example.com', name: 'Former Pro' } },
  ]
  return rows.map((row) => buyerFromSubscription(row, now)).filter((b): b is Buyer => b !== null)
}

/** Active subscriptions, one person per email. A trial is also counted in Pro. */
export function countBuyers(buyers: Buyer[]): BuyerCounts {
  const emails = (plan: 'basic' | 'pro', trial = false) => {
    const set = new Set<string>()
    for (const b of buyers) {
      if (b.status !== 'active' || b.plan !== plan || !b.email) continue
      if (trial && !b.trial) continue
      set.add(b.email)
    }
    return set.size
  }
  return { basic: emails('basic'), pro: emails('pro'), trial: emails('pro', true) }
}
