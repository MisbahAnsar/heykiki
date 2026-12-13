import type { ReactNode } from 'react'
import { SignOutButton } from '@/components/SignOut'
import { AppShell, type ShellNavItem } from '@/components/app/chrome'

export type AdminSection = 'analytics' | 'discounts' | 'customers'

const NAV: { id: AdminSection; label: string; href: string }[] = [
  { id: 'analytics', label: 'Analytics', href: '/admin' },
  { id: 'discounts', label: 'Discounts', href: '/admin/discounts' },
  { id: 'customers', label: 'Customers', href: '/admin/customers' },
]

const signOutHeader = 'inline-flex h-8 items-center rounded-lg border border-[#ddd] bg-white px-3 text-[13px] font-medium text-ink transition hover:bg-wash'
const signOutSidebar = 'text-left text-[13px] font-medium text-white/75 hover:text-white'

/** Owner chrome: Analytics, Discounts and Customers, with sign-out in the sidebar and the header. */
export function AdminShell({
  section,
  tools,
  footer,
  children,
  plain = false,
}: {
  section: AdminSection
  tools?: ReactNode
  footer?: ReactNode
  children: ReactNode
  plain?: boolean
}) {
  const nav: ShellNavItem[] = NAV.map((item) => ({
    id: item.id,
    label: item.label,
    href: item.href,
    active: item.id === section,
  }))
  return (
    <AppShell
      product="Admin"
      nav={nav}
      plain={plain}
      className={section === 'analytics' ? 'analytics-ui' : ''}
      tools={
        <>
          {tools}
          <SignOutButton track="signout:admin" className={signOutHeader} />
        </>
      }
      footer={
        <div className="grid gap-3">
          {footer}
          <SignOutButton track="signout:admin" className={signOutSidebar} />
        </div>
      }
    >
      {children}
    </AppShell>
  )
}
