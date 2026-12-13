import type { Metadata } from 'next'
import { notFound, redirect } from 'next/navigation'
import { currentUserIsOwner } from '@/lib/analytics/auth'

export const metadata: Metadata = { title: 'Analytics', robots: { index: false, follow: false, nocache: true }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

/** Old address. Owners land on /admin; everyone else still gets the ordinary 404. */
export default async function AnalyticsPage() {
  if (!(await currentUserIsOwner())) notFound()
  redirect('/admin')
}
