import { GhostTile } from '@/components/GhostMark'

export default function AccountLoading() {
  return (
    <div className="min-h-dvh bg-[#f3f3f0]">
      <header className="border-b border-line bg-white">
        <div className="mx-auto flex h-14 w-full max-w-[1120px] items-center gap-2.5 px-4 text-[15px] font-semibold tracking-[-0.02em] sm:px-6">
          <GhostTile className="size-8" />
          HeyKiki <span className="font-normal text-ink-3">Account</span>
        </div>
      </header>
      <main className="mx-auto w-full max-w-[1120px] px-4 py-8 sm:px-6" aria-busy="true">
        <div className="h-36 animate-pulse rounded-2xl border border-line bg-white" />
        <div className="mt-5 grid gap-5 lg:grid-cols-[minmax(0,340px)_minmax(0,1fr)]">
          <div className="h-80 animate-pulse rounded-2xl border border-line bg-white" />
          <div className="grid gap-3 sm:grid-cols-2">
            {Array.from({ length: 4 }, (_, i) => <div key={i} className="h-24 animate-pulse rounded-2xl border border-line bg-white" />)}
          </div>
        </div>
      </main>
    </div>
  )
}
