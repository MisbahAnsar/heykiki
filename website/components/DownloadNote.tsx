import { DOWNLOAD_REQUIREMENTS } from '@/lib/site'

export function DownloadNote({ className = '' }: { className?: string }) {
  return (
    <p className={`text-[12.5px] leading-[1.5] text-ink-3 ${className}`.trim()}>
      {DOWNLOAD_REQUIREMENTS}
    </p>
  )
}
