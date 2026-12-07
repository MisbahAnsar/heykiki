import { LIVE_DODO_PRODUCT_ID } from '@/lib/site'
import { discountsJson, discountsOwnerRoute } from '@/lib/discounts/api'
import { dodoDiscounts, dodoKeyConfigured, dodoModeLabel, logDiscountAction } from '@/lib/discounts/client'
import { parseCreateBody } from '@/lib/discounts/validate'
import { MISSING_KEY_MESSAGE } from '@/lib/discounts/errors'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

function productId() {
  const id = (process.env.NEXT_PUBLIC_DODO_PRODUCT_ID ?? '').trim()
  return id || LIVE_DODO_PRODUCT_ID
}

export const GET = (req: Request) =>
  discountsOwnerRoute(req, async () => {
    if (!dodoKeyConfigured()) return discountsJson(503, { error: MISSING_KEY_MESSAGE, mode: dodoModeLabel() })
    const r = await dodoDiscounts('GET', '/discounts?page_size=100&page_number=0')
    if (!r.ok) return discountsJson(r.status >= 400 && r.status < 600 ? r.status : 502, { error: r.error })
    const items = r.body && typeof r.body === 'object' && Array.isArray((r.body as { items?: unknown }).items)
      ? (r.body as { items: unknown[] }).items
      : []
    return discountsJson(200, { mode: dodoModeLabel(), items })
  })

export const POST = (req: Request) =>
  discountsOwnerRoute(req, async (email) => {
    if (!dodoKeyConfigured()) return discountsJson(503, { error: MISSING_KEY_MESSAGE })
    const body = await req.json().catch(() => null)
    const parsed = parseCreateBody(body, productId())
    if (!parsed.ok) return discountsJson(400, { error: parsed.error })
    const r = await dodoDiscounts('POST', '/discounts', parsed.payload)
    const createdCode = r.ok && r.body && typeof r.body === 'object' && typeof (r.body as { code?: unknown }).code === 'string'
      ? (r.body as { code: string }).code
      : parsed.code
    logDiscountAction({ action: 'create', email, code: createdCode, ok: r.ok })
    if (!r.ok) return discountsJson(r.status >= 400 && r.status < 600 ? r.status : 502, { error: r.error })
    return discountsJson(200, r.body)
  })
