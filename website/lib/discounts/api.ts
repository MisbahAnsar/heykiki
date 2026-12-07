import 'server-only'
import { currentUserIsOwner, getAuthUser, ownerEmails } from '../analytics/auth'
import { notFoundResponse } from '../analytics/api'
import { json } from '../http'
import { clientIp, rateLimited } from '../ratelimit'
import { adminGate } from './auth.ts'

const JSON_HEADERS = { 'cache-control': 'no-store', 'x-robots-tag': 'noindex, nofollow, noarchive' }

export const discountsJson = (status: number, body: unknown) =>
  Response.json(body, { status, headers: JSON_HEADERS })

/**
 * 404 for anyone who is not a signed-in allowlisted admin, before the body is read or Dodo is called.
 * Rate-limits mutating methods at 10/minute even for the admin.
 */
export async function discountsOwnerRoute(
  req: Request,
  handler: (email: string) => Promise<Response>,
): Promise<Response> {
  if (!(await currentUserIsOwner())) return notFoundResponse()
  const gate = adminGate(await getAuthUser(), ownerEmails())
  const email = gate.ok ? gate.email : 'unknown'
  if (req.method !== 'GET' && rateLimited('discounts-mutate', email || clientIp(req), 10)) {
    return json(429, { error: 'slow down' })
  }
  return handler(email)
}
