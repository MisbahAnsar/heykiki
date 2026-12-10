import { AppShell } from '@/components/app/chrome'

export default function AnalyticsLoading() {
  return (
    <AppShell product="Analytics" nav={[{ id: 'overview', label: 'Overview', active: true }, { id: 'users', label: 'Users' }]}>
      <main className="mx-auto w-full max-w-[1400px]" aria-busy="true">
        <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
          {Array.from({ length: 4 }, (_, i) => <div key={i} className="app-surface h-[108px] animate-pulse rounded-[22px]" />)}
        </div>
        <div className="mt-5 grid gap-5 xl:grid-cols-[minmax(0,1.55fr)_minmax(280px,0.9fr)]">
          <div className="app-surface h-[360px] animate-pulse rounded-[24px]" />
          <div className="app-surface h-[360px] animate-pulse rounded-[24px]" />
        </div>
      </main>
    </AppShell>
  )
}
