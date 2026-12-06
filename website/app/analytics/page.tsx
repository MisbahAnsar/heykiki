import type { Metadata } from 'next'
import { cookies } from 'next/headers'
import { notFound } from 'next/navigation'
import { Dashboard } from '@/components/analytics/Dashboard'
import { currentUserIsOwner } from '@/lib/analytics/auth'
import { rangeForPreset, TZ_COOKIE, validTimeZone } from '@/lib/analytics/range'
import { getStore } from '@/lib/analytics/store'
import type { Overview } from '@/lib/analytics/types'

export const metadata: Metadata = { title: 'Analytics', robots: { index: false, follow: false, nocache: true }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

export default async function AnalyticsPage() {
  if (!(await currentUserIsOwner())) notFound()
  const store = await getStore()
  const kind = store?.kind ?? 'none'
  let initialOverview: Overview | null = null
  let initialQs = ''
  const tzRaw = (await cookies()).get(TZ_COOKIE)?.value ?? ''
  const tz = validTimeZone(tzRaw) ? tzRaw : ''
  if (store && tz) {
    const range = rangeForPreset('7d', tz)
    if (range) {
      initialQs = `from=${encodeURIComponent(range.from.toISOString())}&to=${encodeURIComponent(range.to.toISOString())}&tz=${encodeURIComponent(tz)}`
      try { initialOverview = await store.overview({ from: range.from.toISOString(), to: range.to.toISOString(), tz, bucket: 'day' }) } catch { initialOverview = null }
    }
  }
  return <Dashboard storeKind={kind} initialOverview={initialOverview} initialQs={initialQs} initialTz={tz} />
}
