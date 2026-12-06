import type { Metadata } from 'next'
import { LegalPage } from '@/components/LegalPage'
import { CONTACT_EMAIL } from '@/lib/site'

export const metadata: Metadata = { title: 'Refunds', description: 'How cancelling and refunds work for HeyKiki Pro.' }

export default function Refunds() {
  return (
    <LegalPage
      title="refunds."
      updated="19 november 2026"
      intro="the free app costs nothing. this page is about the pro subscription."
    >
      <section>
        <h2>try before you pay</h2>
        <p>pro starts with a 7-day free trial at checkout, so you can see if kiki is for you before paying. a card is required to start it, and the first payment happens on day 8. to avoid being charged, cancel before then through the link in the dodo receipt email, or email us (see below).</p>
      </section>
      <section>
        <h2>cancelling</h2>
        <p>to cancel, email <a href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a> from the address you used to buy, ideally a few days before your next renewal. we cancel it and confirm by email. cancelling stops future renewals, and the license key stops working once the subscription ends.</p>
      </section>
      <section>
        <h2>refunds</h2>
        <p>if pro isn’t right for you, email <a href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a> within 7 days of a payment and we will refund it. include the email address you used to buy. refunds are returned to the original payment method by Dodo Payments and can take a few business days to appear. a refunded key is switched off.</p>
      </section>
      <section>
        <h2>something went wrong?</h2>
        <p>if you were charged by mistake, your key didn’t arrive, or pro isn’t working, write to us first. we’ll fix it or refund you.</p>
      </section>
    </LegalPage>
  )
}
