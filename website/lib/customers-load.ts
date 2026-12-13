import 'server-only'
import { buyerFromSubscription, type Buyer } from './customers.ts'
import { dodoDiscounts } from './discounts/client.ts'

const PAGE = 100
const MAX_PAGES = 20

function itemsOf(body: unknown): unknown[] {
  if (Array.isArray(body)) return body
  if (!body || typeof body !== 'object') return []
  const items = (body as { items?: unknown }).items
  return Array.isArray(items) ? items : []
}

/** Every Dodo subscription, newest last in the raw pages. Stops when a page is short or after 2,000 rows. */
export async function loadBuyers(now = new Date()): Promise<{ ok: true; buyers: Buyer[] } | { ok: false; error: string }> {
  const buyers: Buyer[] = []
  for (let page = 0; page < MAX_PAGES; page++) {
    const res = await dodoDiscounts('GET', `/subscriptions?page_size=${PAGE}&page_number=${page}`)
    if (!res.ok) return { ok: false, error: res.error }
    const items = itemsOf(res.body)
    for (const item of items) {
      const buyer = buyerFromSubscription(item, now)
      if (buyer) buyers.push(buyer)
    }
    if (items.length < PAGE) break
  }
  buyers.sort((a, b) => (a.createdAt < b.createdAt ? 1 : a.createdAt > b.createdAt ? -1 : a.email.localeCompare(b.email)))
  return { ok: true, buyers }
}
