import 'server-only'
import { createClient, type SupabaseClient } from '@supabase/supabase-js'

/** Server-only client with the secret key. Never import from client components. */
export function createAdminClient(): SupabaseClient | null {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL ?? ''
  const key = process.env.SUPABASE_SECRET_KEY ?? ''
  if (!url.startsWith('https://') || key.length < 20) return null
  return createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } })
}
