import 'server-only'
import { currentUserIsOwner } from './auth'
import { getStore } from './store'
import type { AnalyticsStore } from './types.ts'

const HEADERS = { 'cache-control': 'no-store', 'x-robots-tag': 'noindex, nofollow, noarchive' }

/** A plain 404 with no hint that anything lives here. Used for everyone who is not the owner. */
export const notFoundResponse = () => new Response('Not Found', { status: 404, headers: { ...HEADERS, 'content-type': 'text/plain; charset=utf-8' } })
export const jsonOk = (body: unknown) => Response.json(body, { headers: HEADERS })
export const jsonError = (status: number, error: string) => Response.json({ error }, { status, headers: HEADERS })

/**
 * Wraps an owner-only data route: signed-out visitors, signed-in non-owners and everyone else get the same plain 404 BEFORE
 * any parameter is read or any query is made. Every analytics data route must go through this.
 */
export async function ownerRoute(req: Request, handler: (url: URL, store: AnalyticsStore) => Promise<Response>): Promise<Response> {
  if (!(await currentUserIsOwner())) return notFoundResponse()
  const store = await getStore()
  if (!store) return jsonError(503, 'not_configured')
  try {
    return await handler(new URL(req.url), store)
  } catch (err) {
    console.error('analytics query failed:', err instanceof Error ? err.message : 'unknown error')
    return jsonError(500, 'failed')
  }
}
