import Image from 'next/image'

export type AppIconName =
  | 'accessibility' | 'apple-calendar' | 'apple-music' | 'apps' | 'battery' | 'brave' | 'calculator' | 'clock' | 'downloads'
  | 'finder' | 'focus' | 'google-meet' | 'heykiki' | 'macbook' | 'mail' | 'microphone' | 'notes' | 'notifications'
  | 'passwords' | 'privacy' | 'reminders' | 'settings' | 'shortcuts' | 'spotify' | 'spotlight' | 'teams' | 'textedit'
  | 'wallet' | 'zoom'

/** App Store artwork is a full square; the icons taken from macOS carry their own shape and margin. */
const square = new Set<AppIconName>(['google-meet', 'zoom', 'teams'])

/** The real icon of an app or a Mac setting (public/icons). Always decorative: the text beside it names the thing. */
export function AppIcon({ name, size = 40, fluid = false, className = '' }: {
  name: AppIconName; size?: number
  /** Sized by the classes passed in (with the text, or by screen width) instead of `size` pixels. */
  fluid?: boolean
  className?: string
}) {
  const shape = square.has(name) ? 'rounded-[22%] p-0 ring-1 ring-black/10 scale-[0.84]' : ''
  // Both sides set: a bare image in a flex row would stretch to the row's height.
  return <Image src={`/icons/${name}.png`} alt="" width={size} height={size} style={fluid ? undefined : { width: size, height: size }} className={`shrink-0 ${shape} ${className}`.trim()} />
}
