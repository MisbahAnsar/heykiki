import type { Metadata } from 'next'
import { LegalPage } from '@/components/LegalPage'
import { CONTACT_EMAIL } from '@/lib/site'
import { pageMetadata } from '@/lib/seo'

export const metadata: Metadata = pageMetadata({
  title: 'Refunds',
  description: 'How cancelling and refunds work for HeyKiki Pro.',
  path: '/refunds',
})

export default function Refunds() {
  return (
    <LegalPage
      title="refunds."
      updated="9 december 2026"
      intro="the download is free. this page is about basic and pro subscriptions."
    >
      <section>
        <h2>try before you pay</h2>
        <p>pro starts with a 7-day free trial at checkout. a card is required to start it, and the first payment happens on day 8. basic has no trial. to avoid being charged for pro, cancel before day 8 through the link in the dodo receipt email, or email us (see below).</p>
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
