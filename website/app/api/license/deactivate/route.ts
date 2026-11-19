import { cleanKey, cleanText, dodoPost } from '@/lib/dodo'
import { clientIp, rateLimited } from '@/lib/ratelimit'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

const json = (status: number, body: unknown) => Response.json(body, { status, headers: { 'cache-control': 'no-store' } })

// Frees this Mac's activation so the key can be used on another Mac.
export async function POST(req: Request) {
  if (rateLimited('license-deactivate', clientIp(req), 10)) return json(429, { error: 'slow down' })
  const body = await req.json().catch(() => null)
  const key = cleanKey(body?.license_key)
  const instance = cleanText(body?.license_key_instance_id, 80)
  if (!key || !instance) return json(400, { error: 'license_key and license_key_instance_id are required' })

  const r = await dodoPost('/licenses/deactivate', { license_key: key, license_key_instance_id: instance })
  if (!r) return json(502, { error: 'license service unreachable' })
  if (r.status >= 200 && r.status < 300) return json(200, { ok: true })
  if ([403, 404].includes(r.status)) return json(r.status, { error: 'rejected' })
  return json(502, { error: 'license service error' })
}
