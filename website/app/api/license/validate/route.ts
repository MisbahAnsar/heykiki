import { cleanKey, cleanText, dodoPost } from '@/lib/dodo'
import { clientIp, rateLimited } from '@/lib/ratelimit'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

const json = (status: number, body: unknown) => Response.json(body, { status, headers: { 'cache-control': 'no-store' } })

// Is this key (and, if given, this Mac's activation) still valid? Subscriptions that are cancelled,
// on hold or refunded make the key invalid on Dodo's side.
export async function POST(req: Request) {
  if (rateLimited('license-validate', clientIp(req), 30)) return json(429, { error: 'slow down' })
  const body = await req.json().catch(() => null)
  const key = cleanKey(body?.license_key)
  if (!key) return json(400, { error: 'license_key is required' })
  const instance = body?.license_key_instance_id == null ? null : cleanText(body.license_key_instance_id, 80)

  const r = await dodoPost('/licenses/validate', { license_key: key, ...(instance ? { license_key_instance_id: instance } : {}) })
  if (!r) return json(502, { error: 'license service unreachable' })
  if (r.status === 200 && typeof r.body?.valid === 'boolean') return json(200, { valid: r.body.valid })
  if (r.status === 404) return json(404, { error: 'rejected' })
  if (r.status === 403) return json(403, { error: 'rejected' })
  return json(502, { error: 'license service error' })
}
