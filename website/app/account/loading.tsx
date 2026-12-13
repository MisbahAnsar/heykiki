import { AppShell } from '@/components/app/chrome'

const bone = 'rounded-xl border border-[#e6e6e2] bg-white'

export default function AccountLoading() {
  return (
    <AppShell
      plain
      product="Account"
      nav={[
        { id: 'profile', label: 'Profile', active: true },
        { id: 'plan', label: 'Plan' },
        { id: 'mac', label: 'Mac app' },
        { id: 'activity', label: 'Activity' },
      ]}
    >
      <main className="mx-auto w-full max-w-[920px]" aria-busy="true">
        <div className={`${bone} h-36 animate-pulse`} />
        <div className="mt-4 grid gap-4 lg:grid-cols-2">
          <div className={`${bone} h-72 animate-pulse`} />
          <div className={`${bone} h-72 animate-pulse`} />
        </div>
        <div className={`${bone} mt-8 h-24 animate-pulse`} />
      </main>
    </AppShell>
  )
}
