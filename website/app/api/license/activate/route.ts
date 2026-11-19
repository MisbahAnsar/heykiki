import { cleanKey, cleanText, dodoPost } from '@/lib/dodo'
import { clientIp, rateLimited } from '@/lib/ratelimit'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

const json = (status: number, body: unknown) => Response.json(body, { status, headers: { 'cache-control': 'no-store' } })

// The app sends a licence key and a device name; Dodo creates an "activation" for this Mac.
export async function POST(req: Request) {
  if (rateLimited('license-activate', clientIp(req), 10)) return json(429, { error: 'slow down' })
  const body = await req.json().catch(() => null)
  const key = cleanKey(body?.license_key)
  const name = cleanText(body?.name, 80)
  if (!key || !name) return json(400, { error: 'license_key and name are required' })

  const r = await dodoPost('/licenses/activate', { license_key: key, name })
  if (!r) return json(502, { error: 'license service unreachable' })
  if (r.status === 201 || r.status === 200) {
    return json(201, { instance_id: r.body?.id, email: r.body?.customer?.email ?? null, product: r.body?.product?.name ?? null })
  }
  // 403 = key not active, 404 = no such key, 422 = activation limit reached.
  if ([403, 404, 422].includes(r.status)) return json(r.status, { error: 'rejected' })
  return json(502, { error: 'license service error' })
}
