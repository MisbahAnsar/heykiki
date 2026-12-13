import Image from 'next/image'

/** Kiki the ghost - same silhouette as the app's menu bar icon. */
export function GhostMark({ className = '', eyes = '#131316' }: { className?: string; eyes?: string }) {
  return (
    <svg className={className} viewBox="0 0 64 64" fill="none" aria-hidden="true">
      <path
        d="M32 5C18.7 5 9.5 14.9 9.5 28.6v21.1c0 3.5 3.9 5.4 6.6 3.3l.4-.3c2.4-1.8 5.6-1.8 8 0l.7.5c2.8 2.1 6.6 2.1 9.4 0l.7-.5c2.4-1.8 5.6-1.8 8 0l.4.3c2.7 2.1 6.6.2 6.6-3.3V28.6C50.3 14.9 45.3 5 32 5Z"
        fill="currentColor"
        transform="translate(2.1 0)"
      />
      <circle cx="25" cy="27" r="3.7" fill={eyes} />
      <circle cx="39" cy="27" r="3.7" fill={eyes} />
    </svg>
  )
}

/** The logo mark: the Mac app's own icon, without the margin macOS adds around it. */
export function GhostTile({ className = '' }: { className?: string }) {
  return <Image src="/icons/heykiki-mark.png" alt="" width={88} height={88} priority className={`shrink-0 ${className}`} />
}
