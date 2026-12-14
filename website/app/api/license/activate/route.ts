import { cleanKey, cleanText, DODO_BASE, dodoPost } from '@/lib/dodo'
import { json } from '@/lib/http'
import { lookupPlan } from '@/lib/license-plan'
import { resolvePlanFromDodo } from '@/lib/plan'
import { licenseRequest } from '@/lib/license-guard'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

// The app sends a licence key and a device name; Dodo creates an "activation" for this Mac.
export async function POST(req: Request) {
  const request = await licenseRequest(req, 'license-activate', 10)
  if (!request.ok) return request.response
  const body = request.body
  const key = cleanKey(body?.license_key)
  const name = cleanText(body?.name, 80)
  if (!key || !name) return json(400, { error: 'license_key and name are required' })

  const r = await dodoPost('/licenses/activate', { license_key: key, name })
  if (!r) return json(502, { error: 'license service unreachable' })
  if (r.status === 201 || r.status === 200) {
    let { plan, productId } = resolvePlanFromDodo(r.body)
    // With the Dodo API key, the subscription and purchase date settle it (old $9.99 Pro keys stay Pro).
    const found = await lookupPlan({ key, instanceId: String(r.body?.id ?? '') }, { apiKey: process.env.DODO_API_KEY, base: DODO_BASE, fetch })
    if (found) ({ plan, productId } = found)
    return json(201, {
      instance_id: r.body?.id,
      email: r.body?.customer?.email ?? null,
      product: r.body?.product?.name ?? null,
      plan,
      product_id: productId,
    })
  }
  // 403 = key not active, 404 = no such key, 422 = activation limit reached.
  if ([403, 404, 422].includes(r.status)) return json(r.status, { error: 'rejected' })
  return json(502, { error: 'license service error' })
}
