import 'server-only'
import { supabaseStore } from './store-supabase.ts'
import type { AnalyticsStore } from './types.ts'

let cached: AnalyticsStore | null | undefined

/**
 * Where events live.
 *  - production / preview: Supabase, when NEXT_PUBLIC_SUPABASE_URL and SUPABASE_SECRET_KEY are set; otherwise null
 *    (the collector silently drops events, the dashboard says it is not set up). Never the in-memory store.
 *  - `next dev` without a secret key: an in-memory store so the feature can be tried locally.
 */
export async function getStore(): Promise<AnalyticsStore | null> {
  if (cached !== undefined) return cached
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL ?? ''
  const key = process.env.SUPABASE_SECRET_KEY ?? ''
  if (url.startsWith('https://') && key.length > 20) cached = supabaseStore(url, key)
  else if (process.env.NODE_ENV === 'development') cached = (await import('./store-memory.ts')).memoryStore()
  else cached = null
  return cached
}
