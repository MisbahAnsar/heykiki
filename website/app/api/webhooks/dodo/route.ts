import { createHmac, timingSafeEqual } from 'node:crypto'
import { json } from '@/lib/http'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

// Dodo Standard Webhooks. We verify HMAC when DODO_PAYMENTS_WEBHOOK_KEY is set, then ack.
// Events we care about (no payload logging — never log the key, signature, or body):
//   subscription.active, subscription.renewed, subscription.on_hold,
//   subscription.cancelled, subscription.expired, subscription.plan_changed,
//   payment.succeeded, refund.succeeded

const MAX_SKEW_SEC = 5 * 60

function signingKey(secret: string): Buffer {
  const s = secret.trim()
  if (s.startsWith('whsec_')) return Buffer.from(s.slice('whsec_'.length), 'base64')
  return Buffer.from(s, 'utf8')
}

function header(req: Request, name: string): string {
  return (req.headers.get(name) ?? '').trim()
}

function signaturesMatch(expected: string, provided: string): boolean {
  const a = Buffer.from(expected)
  const b = Buffer.from(provided)
  if (a.length !== b.length) return false
  return timingSafeEqual(a, b)
}

function verifyHmac(raw: string, req: Request, secret: string): boolean {
  const id = header(req, 'webhook-id') || header(req, 'svix-id')
  const timestamp = header(req, 'webhook-timestamp') || header(req, 'svix-timestamp')
  const signature = header(req, 'webhook-signature') || header(req, 'svix-signature')
  if (!id || !timestamp || !signature) return false
  const ts = Number(timestamp)
  if (!Number.isFinite(ts) || Math.abs(Date.now() / 1000 - ts) > MAX_SKEW_SEC) return false
  const expected = createHmac('sha256', signingKey(secret)).update(`${id}.${timestamp}.${raw}`).digest('base64')
  return signature.split(/\s+/).some((part) => {
    const [, value] = part.split(',')
    return !!value && signaturesMatch(expected, value)
  })
}

export async function POST(req: Request) {
  const raw = await req.text()
  const key = (process.env.DODO_PAYMENTS_WEBHOOK_KEY ?? '').trim()
  if (key && !verifyHmac(raw, req, key)) return json(401, { error: 'invalid signature' })
  return json(200, { received: true })
}
