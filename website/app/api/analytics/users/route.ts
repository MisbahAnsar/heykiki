import { jsonOk, ownerRoute } from '@/lib/analytics/api'
import { intParam } from '@/lib/analytics/range'

export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

export const GET = (req: Request) =>
  ownerRoute(req, async (url, store) => {
    const q = (url.searchParams.get('q') ?? '').trim().slice(0, 100)
    const offset = intParam(url.searchParams.get('offset'), 0, 0, 100_000)
    const limit = intParam(url.searchParams.get('limit'), 20, 1, 100)
    return jsonOk(await store.users(q, offset, limit))
  })
