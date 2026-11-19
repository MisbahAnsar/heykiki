// Public Supabase settings (safe in the browser: the publishable key only works within row-level security).
export const SUPABASE_URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? ''
export const SUPABASE_KEY = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY ?? ''
export const supabaseConfigured = SUPABASE_URL.startsWith('https://') && SUPABASE_KEY.length > 20
