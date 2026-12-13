import { AdminShell } from '@/components/admin/shell'

export default function AnalyticsLoading() {
  return (
    <AdminShell section="analytics">
      <main className="mx-auto w-full max-w-[1400px]" aria-busy="true" />
    </AdminShell>
  )
}
