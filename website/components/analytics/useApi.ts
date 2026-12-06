'use client'

import { useCallback, useEffect, useState } from 'react'

export type ApiState<T> = { data: T | null; loading: boolean; error: 'not_found' | 'not_configured' | 'failed' | null; reload: () => void }

/** GET a JSON data route. `url = null` means "don't fetch". Aborts the previous request when the url changes. */
export function useApi<T>(url: string | null): ApiState<T> {
  const [data, setData] = useState<T | null>(null)
  const [loading, setLoading] = useState(url !== null)
  const [error, setError] = useState<ApiState<T>['error']>(null)
  const [tick, setTick] = useState(0)

  useEffect(() => {
    if (url === null) { setLoading(false); return }
    const ctl = new AbortController()
    setLoading(true)
    setError(null)
    fetch(url, { cache: 'no-store', signal: ctl.signal, credentials: 'same-origin' })
      .then(async (r) => {
        if (r.status === 404) throw 'not_found'
        if (r.status === 503) throw 'not_configured'
        if (!r.ok) throw 'failed'
        return (await r.json()) as T
      })
      .then((d) => { setData(d); setLoading(false) })
      .catch((e) => {
        if (ctl.signal.aborted) return
        setError(e === 'not_found' || e === 'not_configured' ? e : 'failed')
        setLoading(false)
      })
    return () => ctl.abort()
  }, [url, tick])

  const reload = useCallback(() => setTick((t) => t + 1), [])
  return { data, loading, error, reload }
}
