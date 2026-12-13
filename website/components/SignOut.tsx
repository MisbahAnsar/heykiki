import type { ReactNode } from 'react'

export function SignOutButton({
  className,
  track = 'signout:site',
  children = 'Sign out',
}: {
  className?: string
  track?: string
  children?: ReactNode
}) {
  return (
    <form action="/auth/signout" method="post" className="contents">
      <button type="submit" data-track={track} className={className}>
        {children}
      </button>
    </form>
  )
}
