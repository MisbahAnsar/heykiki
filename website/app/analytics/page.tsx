import type { Metadata } from 'next'
import { notFound } from 'next/navigation'
import { Dashboard } from '@/components/analytics/Dashboard'
import { currentUserIsOwner } from '@/lib/analytics/auth'
import { getStore } from '@/lib/analytics/store'

// Owner-only. Nothing links here. Anyone who is not the signed-in owner gets the normal 404 page, decided on the server.
export const metadata: Metadata = { title: 'Analytics', robots: { index: false, follow: false, nocache: true }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'

export default async function AnalyticsPage() {
  if (!(await currentUserIsOwner())) notFound()
  const store = await getStore()
  return <Dashboard storeKind={store?.kind ?? 'none'} />
}
