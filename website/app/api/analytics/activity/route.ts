import { jsonError, jsonOk, ownerRoute } from '@/lib/analytics/api'
import { intParam, parseRange } from '@/lib/analytics/range'

export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

export const GET = (req: Request) =>
  ownerRoute(req, async (url, store) => {
    const q = parseRange(url.searchParams)
    if (!q) return jsonError(400, 'bad_range')
    const before = url.searchParams.has('before') ? intParam(url.searchParams.get('before'), 0, 1, Number.MAX_SAFE_INTEGER) : null
    const limit = intParam(url.searchParams.get('limit'), 25, 1, 100)
    return jsonOk(await store.activity(q, before || null, limit))
  })
