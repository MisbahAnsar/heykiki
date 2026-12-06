import { jsonError, jsonOk, ownerRoute } from '@/lib/analytics/api'
import { intParam, UUID_RE } from '@/lib/analytics/range'

export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

export const GET = (req: Request) =>
  ownerRoute(req, async (url, store) => {
    const id = (url.searchParams.get('id') ?? '').toLowerCase()
    if (!UUID_RE.test(id)) return jsonError(400, 'bad_id')
    const before = url.searchParams.has('before') ? intParam(url.searchParams.get('before'), 0, 1, Number.MAX_SAFE_INTEGER) : null
    const limit = intParam(url.searchParams.get('limit'), 40, 1, 200)
    return jsonOk(await store.timeline(id, before || null, limit))
  })
