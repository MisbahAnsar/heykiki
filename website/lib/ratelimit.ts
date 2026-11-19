// Tiny in-memory rate limiter. Fine for one server; on serverless it resets per instance, so treat it as a
// speed bump. Move to a shared store (e.g. Upstash Redis) before real traffic.
const hits = new Map<string, number[]>()

export function rateLimited(bucket: string, key: string, max: number, windowMs = 60_000): boolean {
  const id = `${bucket}:${key}`
  const now = Date.now()
  const recent = (hits.get(id) ?? []).filter((t) => now - t < windowMs)
  if (recent.length >= max) { hits.set(id, recent); return true }
  recent.push(now)
  hits.set(id, recent)
  if (hits.size > 5000) hits.clear()
  return false
}

export function clientIp(req: Request): string {
  return req.headers.get('x-forwarded-for')?.split(',')[0]?.trim() || 'local'
}
