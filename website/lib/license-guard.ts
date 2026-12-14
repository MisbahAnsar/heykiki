import { readJson } from './body.ts'
import { json } from './http.ts'
import { clientIp, rateLimited, sharedRateLimited } from './ratelimit.ts'
import { ipSubject } from './usage/meter.ts'
import { usageStore } from './usage/store.ts'

/** The licence routes' bodies are a key, an activation id and a device name. */
export const LICENSE_MAX_BODY_BYTES = 4 * 1024

/**
 * Rate limit (per address, in memory and across instances) and read the body of a licence route. A refusal is 429 or
 * 413, never 403 or 404: the app deletes its licence on those. A body that isn't JSON reads as null, as before.
 */
export async function licenseRequest(req: Request, bucket: string, perMinute: number): Promise<{ ok: true; body: any } | { ok: false; response: Response }> {
  const ip = clientIp(req)
  if (rateLimited(bucket, ip, perMinute)) return { ok: false, response: json(429, { error: 'slow down' }) }
  const store = await usageStore().catch(() => null)
  if (await sharedRateLimited(store, bucket, ipSubject(ip), perMinute)) return { ok: false, response: json(429, { error: 'slow down' }) }
  const read = await readJson(req, LICENSE_MAX_BODY_BYTES)
  if (!read.ok && read.status === 413) return { ok: false, response: json(413, { error: 'request is too large' }) }
  return { ok: true, body: read.ok ? read.body : null }
}
