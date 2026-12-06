import { GhostTile } from '@/components/GhostMark'

export default function AccountLoading() {
  return (
    <div className="min-h-dvh bg-[#fbfbf9]">
      <header className="border-b border-line bg-white">
        <div className="wrap flex h-16 items-center gap-2.5 text-[17px] font-semibold tracking-[-0.02em]">
          <GhostTile className="size-8" />
          heykiki
        </div>
      </header>
      <main className="wrap py-12" aria-busy="true">
        <div className="h-3 w-28 animate-pulse rounded bg-line" />
        <div className="mt-4 h-10 w-64 animate-pulse rounded-lg bg-line" />
        <div className="mt-8 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          {Array.from({ length: 4 }, (_, i) => <div key={i} className="h-24 animate-pulse rounded-[20px] bg-white" />)}
        </div>
        <div className="mt-6 grid gap-4 lg:grid-cols-2">
          <div className="h-72 animate-pulse rounded-[22px] bg-white" />
          <div className="h-72 animate-pulse rounded-[22px] bg-white" />
        </div>
      </main>
    </div>
  )
}
