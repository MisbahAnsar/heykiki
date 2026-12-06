import { jsonError, jsonOk, ownerRoute } from '@/lib/analytics/api'
import { parseRange } from '@/lib/analytics/range'

export const dynamic = 'force-dynamic'

export const GET = (req: Request) =>
  ownerRoute(req, async (url, store) => {
    const q = parseRange(url.searchParams)
    if (!q) return jsonError(400, 'bad_range')
    return jsonOk(await store.overview(q))
  })
