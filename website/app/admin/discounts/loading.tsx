import { AdminShell } from '@/components/admin/shell'

export default function DiscountsLoading() {
  return (
    <AdminShell section="discounts" plain>
      <main className="mx-auto w-full max-w-[1100px]" aria-busy="true">
        <div className="h-9 w-48 animate-pulse rounded-lg bg-[#e6e6e2]" />
        <div className="mt-6 h-64 animate-pulse rounded-[22px] bg-white" />
        <div className="mt-5 h-80 animate-pulse rounded-[22px] bg-white" />
      </main>
    </AdminShell>
  )
}
