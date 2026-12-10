import { AppShell } from '@/components/app/chrome'

export default function AccountLoading() {
  return (
    <AppShell
      product="Account"
      nav={[
        { id: 'profile', label: 'Profile', active: true },
        { id: 'plan', label: 'Plan' },
        { id: 'mac', label: 'Mac app' },
        { id: 'activity', label: 'Activity' },
      ]}
    >
      <main className="mx-auto w-full max-w-[1180px]" aria-busy="true">
        <div className="app-surface h-44 animate-pulse rounded-[28px]" />
        <div className="mt-5 grid grid-cols-2 gap-3 xl:grid-cols-4">
          {Array.from({ length: 4 }, (_, i) => <div key={i} className="app-surface h-28 animate-pulse rounded-[22px]" />)}
        </div>
        <div className="mt-5 grid gap-5 xl:grid-cols-[minmax(0,1.45fr)_minmax(280px,0.9fr)]">
          <div className="app-surface h-80 animate-pulse rounded-[24px]" />
          <div className="app-surface h-80 animate-pulse rounded-[24px]" />
        </div>
      </main>
    </AppShell>
  )
}
