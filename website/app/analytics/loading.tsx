import { AppCanvas, AppHeader } from '@/components/app/chrome'

export default function AnalyticsLoading() {
  return (
    <AppCanvas>
      <AppHeader wide product="Analytics" />
      <main className="mx-auto w-full max-w-[1360px] px-4 py-8 sm:px-6" aria-busy="true">
        <div className="grid grid-cols-2 gap-3 lg:grid-cols-5">
          {Array.from({ length: 5 }, (_, i) => <div key={i} className="app-surface h-[108px] animate-pulse rounded-[22px]" />)}
        </div>
        <div className="mt-3 grid grid-cols-2 gap-3 lg:grid-cols-5">
          {Array.from({ length: 5 }, (_, i) => <div key={i} className="app-surface h-[108px] animate-pulse rounded-[22px]" />)}
        </div>
        <div className="app-surface mt-5 h-[360px] animate-pulse rounded-[24px]" />
      </main>
    </AppCanvas>
  )
}
