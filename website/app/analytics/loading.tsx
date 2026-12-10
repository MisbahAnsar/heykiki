import { GhostMark } from '@/components/GhostMark'

export default function AnalyticsLoading() {
  return (
    <div className="min-h-dvh bg-[#f3f3f0]">
      <header className="border-b border-white/10 bg-[#131316]">
        <div className="mx-auto flex h-14 w-full max-w-[1360px] items-center justify-between gap-3 px-4 sm:px-6">
          <div className="flex items-center gap-2.5 text-[15px] font-semibold tracking-[-0.02em] text-white">
            <span className="inline-grid size-8 place-items-center rounded-[28%] bg-white text-[#131316]">
              <GhostMark className="w-[64%]" />
            </span>
            HeyKiki <span className="font-normal text-white/50">Analytics</span>
          </div>
          <div className="h-8 w-52 animate-pulse rounded-lg bg-white/10" />
        </div>
      </header>
      <main className="mx-auto w-full max-w-[1360px] px-4 py-6 sm:px-6" aria-busy="true">
        <div className="h-6 w-36 animate-pulse rounded-md bg-line" />
        <div className="mt-5 grid grid-cols-2 gap-3 lg:grid-cols-5">
          {Array.from({ length: 5 }, (_, i) => <div key={i} className="h-[92px] animate-pulse rounded-2xl border border-line bg-white" />)}
        </div>
        <div className="mt-3 grid grid-cols-2 gap-3 lg:grid-cols-5">
          {Array.from({ length: 5 }, (_, i) => <div key={i} className="h-[92px] animate-pulse rounded-2xl border border-line bg-white" />)}
        </div>
        <div className="mt-5 h-[360px] animate-pulse rounded-2xl border border-line bg-white" />
      </main>
    </div>
  )
}
