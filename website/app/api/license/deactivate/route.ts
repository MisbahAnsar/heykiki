import { cleanKey, cleanText, dodoPost } from '@/lib/dodo'
import { json } from '@/lib/http'
import { licenseRequest } from '@/lib/license-guard'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

// Frees this Mac's activation so the key can be used on another Mac.
export async function POST(req: Request) {
  const request = await licenseRequest(req, 'license-deactivate', 10)
  if (!request.ok) return request.response
  const body = request.body
  const key = cleanKey(body?.license_key)
  const instance = cleanText(body?.license_key_instance_id, 80)
  if (!key || !instance) return json(400, { error: 'license_key and license_key_instance_id are required' })

  const r = await dodoPost('/licenses/deactivate', { license_key: key, license_key_instance_id: instance })
  if (!r) return json(502, { error: 'license service unreachable' })
  if (r.status >= 200 && r.status < 300) return json(200, { ok: true })
  if ([403, 404].includes(r.status)) return json(r.status, { error: 'rejected' })
  return json(502, { error: 'license service error' })
}
