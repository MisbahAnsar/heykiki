import { GhostTile } from '@/components/GhostMark'

export default function DiscountsLoading() {
  return (
    <div className="min-h-dvh bg-[#fbfbf9]">
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center justify-between gap-3">
          <div className="flex items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]">
            <GhostTile className="size-8" />
            heykiki <span className="hidden font-normal text-ink-3 min-[420px]:inline">discounts</span>
          </div>
          <div className="h-7 w-24 animate-pulse rounded-full bg-wash" />
        </div>
      </header>
      <main className="wrap py-8" aria-busy="true">
        <div className="h-9 w-48 animate-pulse rounded-lg bg-line" />
        <div className="mt-6 h-64 animate-pulse rounded-[22px] bg-white" />
        <div className="mt-5 h-80 animate-pulse rounded-[22px] bg-white" />
      </main>
    </div>
  )
}
