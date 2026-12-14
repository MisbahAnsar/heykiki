// Request bodies read with a byte cap, whether or not the client sent Content-Length.

export type BodyResult = { ok: true; body: unknown } | { ok: false; status: 400 | 413 }

/** Parses a JSON body of at most `maxBytes`; 413 past the cap, 400 for anything that isn't JSON. */
export async function readJson(req: Request, maxBytes: number): Promise<BodyResult> {
  const declared = Number(req.headers.get('content-length') ?? 0)
  if (declared > maxBytes) return { ok: false, status: 413 }
  if (!req.body) return { ok: false, status: 400 }
  const reader = req.body.getReader()
  const parts: Uint8Array[] = []
  let size = 0
  try {
    for (let r = await reader.read(); !r.done; r = await reader.read()) {
      size += r.value.byteLength
      if (size > maxBytes) {
        await reader.cancel().catch(() => {})
        return { ok: false, status: 413 }
      }
      parts.push(r.value)
    }
  } catch {
    return { ok: false, status: 400 }
  }
  const bytes = new Uint8Array(size)
  let at = 0
  for (const p of parts) { bytes.set(p, at); at += p.byteLength }
  try {
    return { ok: true, body: JSON.parse(new TextDecoder().decode(bytes)) as unknown }
  } catch {
    return { ok: false, status: 400 }
  }
}
