import type { Metadata } from 'next'
import { notFound } from 'next/navigation'
import { DiscountsAdmin } from '@/components/discounts/DiscountsAdmin'
import { currentUserIsOwner } from '@/lib/analytics/auth'
import { dodoKeyConfigured, dodoModeLabel } from '@/lib/discounts/client'
import { LIVE_DODO_PRODUCT_ID } from '@/lib/site'

export const metadata: Metadata = { title: 'Discounts', robots: { index: false, follow: false, nocache: true }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

export default async function DiscountsPage() {
  if (!(await currentUserIsOwner())) notFound()
  const productId = (process.env.NEXT_PUBLIC_DODO_PRODUCT_ID ?? '').trim() || LIVE_DODO_PRODUCT_ID
  return <DiscountsAdmin configured={dodoKeyConfigured()} mode={dodoModeLabel()} productId={productId} />
}
