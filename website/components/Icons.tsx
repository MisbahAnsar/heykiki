// Small stroke icons (24px grid), drawn for HeyKiki.
type P = { className?: string }
const base = (className = 'size-5') => ({
  className,
  viewBox: '0 0 24 24',
  fill: 'none',
  stroke: 'currentColor',
  strokeWidth: 2,
  strokeLinecap: 'round' as const,
  strokeLinejoin: 'round' as const,
  'aria-hidden': true,
})

export const IconGrid = ({ className }: P) => (
  <svg {...base(className)}><rect x="4" y="4" width="6.5" height="6.5" rx="1.8" /><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.8" /><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.8" /><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.8" /></svg>
)
export const IconMusic = ({ className }: P) => (
  <svg {...base(className)}><path d="M9 18V5l11-2v13" /><circle cx="6" cy="18" r="3" /><circle cx="17" cy="16" r="3" /></svg>
)
export const IconTimer = ({ className }: P) => (
  <svg {...base(className)}><circle cx="12" cy="13" r="8" /><path d="M12 9v4l2.5 2.5M10 2h4M12 2v3" /></svg>
)
export const IconBattery = ({ className }: P) => (
  <svg {...base(className)}><rect x="2" y="7" width="17" height="10" rx="2.5" /><path d="M22 11v2M6 10.5v3M9.5 10.5v3M13 10.5v3" /></svg>
)
export const IconDownload = ({ className }: P) => (
  <svg {...base(className)}><path d="M12 3v12M7 10l5 5 5-5" /><path d="M4 17v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2" /></svg>
)
export const IconCalendar = ({ className }: P) => (
  <svg {...base(className)}><rect x="3" y="4.5" width="18" height="17" rx="3" /><path d="M3 10h18M8 2.5v4M16 2.5v4" /></svg>
)
export const IconClipboard = ({ className }: P) => (
  <svg {...base(className)}><rect x="6" y="4" width="12" height="17" rx="2.5" /><path d="M9 4.5V3.5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v1M9.5 11h5M9.5 15h3" /></svg>
)
export const IconHeadphones = ({ className }: P) => (
  <svg {...base(className)}><path d="M3 18v-5a9 9 0 0 1 18 0v5" /><rect x="3" y="14" width="4.5" height="7" rx="2" /><rect x="16.5" y="14" width="4.5" height="7" rx="2" /></svg>
)
export const IconVolume = ({ className }: P) => (
  <svg {...base(className)}><path d="M11 5 6 9H3v6h3l5 4V5Z" /><path d="M15.5 8.5a5 5 0 0 1 0 7M18.5 5.5a9 9 0 0 1 0 13" /></svg>
)
export const IconSparkle = ({ className }: P) => (
  <svg {...base(className)}><path d="M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8L12 3Z" /><path d="M19 15l.7 2 2 .7-2 .7-.7 2-.7-2-2-.7 2-.7.7-2Z" /></svg>
)
export const IconSunrise = ({ className }: P) => (
  <svg {...base(className)}><path d="M3 18h18M7 18a5 5 0 0 1 10 0M12 4v3M4.9 9.9l1.4 1.4M19.1 9.9l-1.4 1.4M8 21h8" /></svg>
)
export const IconMoon = ({ className }: P) => (
  <svg {...base(className)}><path d="M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5Z" /></svg>
)
export const IconBell = ({ className }: P) => (
  <svg {...base(className)}><path d="M6 9a6 6 0 0 1 12 0c0 6 2.5 7.5 2.5 7.5h-17S6 15 6 9Z" /><path d="M10 20a2 2 0 0 0 4 0" /></svg>
)
export const IconNote = ({ className }: P) => (
  <svg {...base(className)}><path d="M5 3h10l4 4v14H5V3Z" /><path d="M15 3v4h4M8.5 12h7M8.5 16h5" /></svg>
)
export const IconWave = ({ className }: P) => (
  <svg {...base(className)}><path d="M3 12h1.5M7 8v8M10.5 5v14M14 9v6M17.5 7v10M21 11v2" /></svg>
)
export const IconLock = ({ className }: P) => (
  <svg {...base(className)}><rect x="4.5" y="10.5" width="15" height="10.5" rx="2.5" /><path d="M8 10.5V7.5a4 4 0 0 1 8 0v3" /></svg>
)
export const IconHand = ({ className }: P) => (
  <svg {...base(className)}><path d="M8 13V5.5a1.5 1.5 0 0 1 3 0V11M11 10V4a1.5 1.5 0 0 1 3 0v6M14 10V5.5a1.5 1.5 0 0 1 3 0V14a7 7 0 0 1-7 7h-.5a6 6 0 0 1-5-2.7L3 15.5a1.6 1.6 0 0 1 2.6-1.8L8 16" /></svg>
)
export const IconLaptop = ({ className }: P) => (
  <svg {...base(className)}><rect x="4" y="4.5" width="16" height="11" rx="2" /><path d="M2 19.5h20" /></svg>
)
export const IconKey = ({ className }: P) => (
  <svg {...base(className)}><circle cx="7.5" cy="15.5" r="4.5" /><path d="m10.7 12.3 9.8-9.8M17 6l3 3M14.5 8.5l2 2" /></svg>
)
export const IconCheck = ({ className }: P) => (
  <svg {...base(className)}><path d="M5 12.5l4.5 4.5L19 7.5" /></svg>
)
export const IconMinus = ({ className }: P) => (
  <svg {...base(className)}><path d="M6 12h12" /></svg>
)
export const IconArrow = ({ className }: P) => (
  <svg {...base(className)}><path d="M5 12h14M13 6l6 6-6 6" /></svg>
)
export const IconChevron = ({ className }: P) => (
  <svg {...base(className)}><path d="m6 9 6 6 6-6" /></svg>
)
export const IconCard = ({ className }: P) => (
  <svg {...base(className)}><rect x="3" y="5" width="18" height="14" rx="3" /><path d="M3 10h18M7 15h3" /></svg>
)
export const IconTag = ({ className }: P) => (
  <svg {...base(className)}><path d="M12.6 3H20a1 1 0 0 1 1 1v7.4a2 2 0 0 1-.6 1.4l-7.6 7.6a2 2 0 0 1-2.8 0L3.6 14a2 2 0 0 1 0-2.8l7.6-7.6a2 2 0 0 1 1.4-.6Z" /><circle cx="16.5" cy="7.5" r="1.2" /></svg>
)
export const IconAirpods = ({ className }: P) => (
  <svg {...base(className)}><path d="M10 7a3.5 3.5 0 1 0-3.5 3.5H7V19a1.5 1.5 0 0 0 3 0V7Z" /><path d="M14 7a3.5 3.5 0 1 1 3.5 3.5H17V19a1.5 1.5 0 0 1-3 0V7Z" /></svg>
)
export const AppleLogo = ({ className = 'size-4' }: P) => (
  <svg className={className} viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
    <path d="M16.37 12.6c-.02-2.2 1.8-3.27 1.88-3.32-1.03-1.5-2.62-1.7-3.18-1.73-1.35-.14-2.64.8-3.33.8-.69 0-1.74-.78-2.87-.76-1.47.02-2.84.86-3.6 2.18-1.54 2.66-.39 6.6 1.1 8.76.73 1.06 1.6 2.24 2.73 2.2 1.1-.05 1.51-.7 2.84-.7 1.32 0 1.7.7 2.86.68 1.18-.02 1.93-1.07 2.65-2.13.84-1.22 1.18-2.41 1.2-2.47-.03-.01-2.3-.88-2.32-3.5ZM14.2 6.13c.6-.73 1.01-1.75.9-2.76-.87.04-1.92.58-2.54 1.31-.56.64-1.05 1.67-.92 2.66.97.08 1.96-.49 2.56-1.21Z" />
  </svg>
)
