import type { Metadata } from 'next'
import { notFound } from 'next/navigation'
import { DiscountsAdmin } from '@/components/discounts/DiscountsAdmin'
import { currentUserIsOwner } from '@/lib/analytics/auth'
import { dodoKeyConfigured, dodoModeLabel } from '@/lib/discounts/client'
import { DISCOUNT_PLAN_OPTIONS, PRODUCT_IDS } from '@/lib/plan'

export const metadata: Metadata = { title: 'Discounts', robots: { index: false, follow: false, nocache: true }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'
export const preferredRegion = 'sin1'

export default async function DiscountsPage() {
  if (!(await currentUserIsOwner())) notFound()
  return (
    <DiscountsAdmin
      configured={dodoKeyConfigured()}
      mode={dodoModeLabel()}
      plans={DISCOUNT_PLAN_OPTIONS}
      defaultProductId={PRODUCT_IDS.proMonthly}
    />
  )
}
