import { FaqList } from './FaqList'
import { CONTACT_EMAIL } from '@/lib/site'
import { HOME_FAQS } from '@/lib/faq'

export function Faq() {
  return (
    <section id="faq" data-track-section="faq" className="wrap scroll-mt-20 pb-24 sm:pb-32" aria-labelledby="faq-title">
      <div className="grid gap-10 lg:grid-cols-[0.8fr_1.2fr]">
        <div>
          <h2 id="faq-title" className="text-[clamp(38px,5vw,60px)] font-medium leading-[1] tracking-[-0.045em]">questions.</h2>
          <p className="mt-4 text-[16px] text-ink-2">
            stuck on something else? write to{' '}
            <a data-track="contact:faq" className="font-medium text-ink underline decoration-line underline-offset-4 hover:decoration-ink" href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>
          </p>
        </div>
        <FaqList items={HOME_FAQS.map(({ id, question, answer }) => ({ id, question, answer }))} />
      </div>
    </section>
  )
}
