import type { Metadata } from 'next'
import Link from 'next/link'
import { SitePage } from '@/components/SitePage'
import { FaqList } from '@/components/FaqList'
import { JsonLd } from '@/components/JsonLd'
import { breadcrumbList, faqPage } from '@/lib/jsonld'
import { FAQ_PAGE_ITEMS } from '@/lib/faq'
import { pageMetadata } from '@/lib/seo'
import { CONTACT_EMAIL } from '@/lib/site'

export const metadata: Metadata = pageMetadata({
  title: 'FAQ',
  description:
    'Answers about HeyKiki: which Macs it runs on, Basic and Pro, talking to Kiki, privacy, licenses and refunds.',
  path: '/faq',
})

export default function FaqPage() {
  return (
    <>
      <JsonLd data={breadcrumbList([{ name: 'HeyKiki', path: '/' }, { name: 'FAQ', path: '/faq' }])} />
      <JsonLd data={faqPage(FAQ_PAGE_ITEMS)} />
      <SitePage
        title="questions."
        intro="plain answers about the mac app, the notch island, kiki, plans and licenses. the same questions also sit on the homepage."
      >
        <FaqList items={FAQ_PAGE_ITEMS.map(({ id, question, answer }) => ({ id, question, answer }))} />
        <p>
          stuck on something else? write to <a href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
          {' · '}
          <Link href="/features">features</Link>
          {' · '}
          <Link href="/pricing">pricing</Link>
          {' · '}
          <Link href="/">home</Link>
        </p>
      </SitePage>
    </>
  )
}
