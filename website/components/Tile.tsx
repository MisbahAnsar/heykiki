import type { ReactNode } from 'react'

export type Tint = 'leaf' | 'sun' | 'sky' | 'rose' | 'grape' | 'coral' | 'teal' | 'butter' | 'ink'

const gradients: Record<Tint, string> = {
  leaf: 'from-[#5ad97a] to-[#1a9e5b]',
  sun: 'from-[#ffb34d] to-[#fa731f]',
  sky: 'from-[#67aeff] to-[#2a6bec]',
  rose: 'from-[#ff85b3] to-[#ec4080]',
  grape: 'from-[#b38cff] to-[#7a4deb]',
  coral: 'from-[#ff8a6b] to-[#e63d38]',
  teal: 'from-[#4fd9cc] to-[#0f9a9e]',
  butter: 'from-[#ffd84d] to-[#f5a214]',
  ink: 'from-[#3f4452] to-[#101114]',
}

/** Colorful rounded icon tile - the same visual language as the app's Settings. */
export function Tile({ tint, children, size = 'md', className = '' }: { tint: Tint; children: ReactNode; size?: 'xs' | 'sm' | 'md' | 'lg'; className?: string }) {
  const s = size === 'xs' ? 'size-5 rounded-[6px] [&_svg]:size-3' : size === 'sm' ? 'size-7 rounded-[9px] [&_svg]:size-4' : size === 'lg' ? 'size-12 rounded-[15px] [&_svg]:size-6' : 'size-10 rounded-[12px] [&_svg]:size-5'
  return (
    <span
      className={`inline-grid shrink-0 place-items-center bg-gradient-to-br text-white shadow-[0_4px_10px_-3px_rgb(0_0_0/0.25),inset_0_1px_0_rgb(255_255_255/0.35)] ${gradients[tint]} ${s} ${className}`}
    >
      {children}
    </span>
  )
}

/** Inline tile that sits inside big statement text, like dusk's inline mascots. */
export function InlineTile({ tint, children }: { tint: Tint; children: ReactNode }) {
  return (
    <span className="mx-[0.08em] inline-block translate-y-[0.08em] align-baseline">
      <Tile tint={tint} className="!size-[0.9em] !rounded-[0.26em] [&_svg]:!size-[0.5em]">
        {children}
      </Tile>
    </span>
  )
}
