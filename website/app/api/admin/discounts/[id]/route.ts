import { discountsJson, discountsOwnerRoute } from '@/lib/discounts/api'
import { dodoDiscounts, dodoKeyConfigured, logDiscountAction } from '@/lib/discounts/client'
import { MISSING_KEY_MESSAGE } from '@/lib/discounts/errors'
import { parseDiscountId, parseLogCode } from '@/lib/discounts/validate'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

export const DELETE = (req: Request, ctx: { params: Promise<{ id: string }> }) =>
  discountsOwnerRoute(req, async (email) => {
    if (!dodoKeyConfigured()) return discountsJson(503, { error: MISSING_KEY_MESSAGE })
    const { id: raw } = await ctx.params
    const id = parseDiscountId(raw)
    if (!id) return discountsJson(400, { error: 'invalid discount id' })
    const body = await req.json().catch(() => null)
    const code = parseLogCode(body && typeof body === 'object' ? (body as { code?: unknown }).code : null)
    const r = await dodoDiscounts('DELETE', `/discounts/${id}`)
    logDiscountAction({ action: 'delete', email, code, ok: r.ok, discount_id: id })
    if (!r.ok) return discountsJson(r.status >= 400 && r.status < 600 ? r.status : 502, { error: r.error })
    return discountsJson(200, { ok: true })
  })
