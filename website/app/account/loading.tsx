import { AppCanvas, AppHeader } from '@/components/app/chrome'

export default function AccountLoading() {
  return (
    <AppCanvas>
      <AppHeader product="Account" />
      <main className="mx-auto w-full max-w-[1120px] px-4 py-8 sm:px-6" aria-busy="true">
        <div className="app-surface h-44 animate-pulse rounded-[28px]" />
        <div className="mt-5 grid gap-5 lg:grid-cols-[minmax(0,340px)_minmax(0,1fr)]">
          <div className="app-surface h-80 animate-pulse rounded-[24px]" />
          <div className="grid gap-3 sm:grid-cols-2">
            {Array.from({ length: 4 }, (_, i) => <div key={i} className="app-surface h-28 animate-pulse rounded-[22px]" />)}
          </div>
        </div>
      </main>
    </AppCanvas>
  )
}
