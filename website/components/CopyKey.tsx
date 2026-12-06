'use client'

import { useState } from 'react'

export function CopyKey({ value }: { value: string }) {
  const [copied, setCopied] = useState(false)
  return (
    <div className="flex flex-col gap-3 rounded-[20px] bg-wash p-4 sm:flex-row sm:items-center">
      <code className="min-w-0 flex-1 break-all rounded-xl bg-white px-4 py-3 font-mono text-[14.5px] text-ink">{value}</code>
      <button
        type="button"
        data-track="copy:license-key"
        onClick={async () => {
          try { await navigator.clipboard.writeText(value); setCopied(true); window.setTimeout(() => setCopied(false), 2000) } catch {}
        }}
        className="inline-flex h-11 shrink-0 items-center justify-center rounded-full bg-ink px-5 text-[15px] font-medium text-white transition hover:bg-black"
      >
        {copied ? 'copied ✓' : 'copy key'}
      </button>
    </div>
  )
}
