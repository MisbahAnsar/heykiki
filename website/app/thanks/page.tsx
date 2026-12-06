import type { Metadata } from 'next'
import { CopyKey } from '@/components/CopyKey'
import { LegalPage } from '@/components/LegalPage'
import { thanksOutcome } from '@/lib/thanks'

// Dodo redirects here after checkout with ?status=…&license_key=…&email=… (several keys are comma-separated).
// The key is also emailed, so this page is a convenience, never the only copy.
// Query values (license key, email) are never sent to analytics: pageviews use pathname only.
export const metadata: Metadata = { title: 'Thank you', robots: { index: false, follow: false }, referrer: 'no-referrer' }
export const dynamic = 'force-dynamic'

type Params = { [k: string]: string | string[] | undefined }
const one = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v) ?? ''

export default async function Thanks({ searchParams }: { searchParams: Promise<Params> }) {
  const p = await searchParams
  const status = one(p.status).toLowerCase()
  const email = one(p.email)
  const keys = one(p.license_key).split(',').map((k) => k.trim()).filter((k) => k.length >= 8 && k.length <= 128 && !/\s/.test(k)).slice(0, 5)
  const outcome = thanksOutcome(status)
  const failed = outcome === 'failure'
  const pending = outcome === 'pending'
  const showTrial = !failed

  return (
    <LegalPage
      title={failed ? 'payment not completed.' : 'you’re in. thank you!'}
      updated=""
      hideUpdated
      intro={failed
        ? 'it looks like the payment didn’t go through, so nothing was charged to unlock pro. you can try again from the pricing section.'
        : pending
          ? 'your key is on its way. nothing went wrong — checkout is still finishing, and the key is emailed within a few minutes' + (email ? ` to ${email}` : '') + '.'
          : 'welcome to heykiki pro. here is your license key. we’ve also emailed it to you' + (email ? ` at ${email}` : '') + '.'}
    >
      {!failed && (
        <>
          {keys.length > 0 ? (
            <section>
              <h2>your license key{keys.length > 1 ? 's' : ''}</h2>
              <div className="mt-3 grid gap-3">{keys.map((k) => <CopyKey key={k} value={k} />)}</div>
            </section>
          ) : (
            <section>
              <h2>your key is on its way</h2>
              <p>your license key is sent by email within a few minutes. check spam if you don’t see it, or write to us.</p>
            </section>
          )}
          {showTrial && (
            <p>your 7-day trial has started. you’ll be charged on day 8 unless you cancel.</p>
          )}
          <section>
            <h2>turn pro on</h2>
            <ul>
              <li>open heykiki and go to <b>settings › pro</b>.</li>
              <li>paste the key and press <b>activate</b>.</li>
              <li>say hi to kiki. 👻</li>
            </ul>
            <p>a key works on up to 2 macs. to move it, press “deactivate on this mac” in settings first.</p>
          </section>
        </>
      )}
    </LegalPage>
  )
}
