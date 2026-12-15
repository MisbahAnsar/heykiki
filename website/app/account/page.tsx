import type { Metadata } from 'next'
import { redirect } from 'next/navigation'
import { AccountDashboard } from '@/components/account/Dashboard'
import { loadAccount, withPreviewStats } from '@/lib/account/data'

export const metadata: Metadata = { title: 'Account', robots: { index: false, follow: false } }
export const dynamic = 'force-dynamic'

export default async function Account({ searchParams }: { searchParams: Promise<{ preview?: string }> }) {
  const account = await loadAccount()
  if (!account) redirect('/login')
  const preview = process.env.NODE_ENV === 'development' && (await searchParams).preview === '1'
  return <AccountDashboard account={preview && account.isOwner ? withPreviewStats(account) : account} />
}
