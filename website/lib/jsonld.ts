import { DOWNLOAD_URL, BASIC_PRICE, BASIC_YEARLY_PRICE, PRO_PRICE, PRO_YEARLY_PRICE } from '@/lib/site'
import { SITE_URL } from '@/lib/seo'
import type { FaqItem } from '@/lib/faq'

const ORG_ID = `${SITE_URL}/#organization`
const SITE_ID = `${SITE_URL}/#website`
const APP_ID = `${SITE_URL}/#app`

export function homeGraph() {
  return {
    '@context': 'https://schema.org',
    '@graph': [
      {
        '@type': 'Organization',
        '@id': ORG_ID,
        name: 'HeyKiki',
        url: SITE_URL,
        logo: `${SITE_URL}/icons/heykiki.png`,
        sameAs: ['https://x.com/Misbahtwts', 'https://github.com/MisbahAnsar/heykiki'],
      },
      {
        '@type': 'WebSite',
        '@id': SITE_ID,
        name: 'HeyKiki',
        url: SITE_URL,
        publisher: { '@id': ORG_ID },
      },
      {
        '@type': 'SoftwareApplication',
        '@id': APP_ID,
        name: 'HeyKiki',
        operatingSystem: 'macOS 14 or later (Apple silicon)',
        applicationCategory: 'UtilitiesApplication',
        description:
          'A native macOS app that lives in the MacBook notch. Hovering opens a black island for music, a focus timer and short notices. Clicking opens a Command Panel. Typed Kiki is on Basic and Pro. Voice in and out is Pro only.',
        url: SITE_URL,
        downloadUrl: `${SITE_URL}${DOWNLOAD_URL}`,
        softwareVersion: '1.0.0',
        datePublished: '2026-12-28',
        screenshot: `${SITE_URL}/og-heykiki.png`,
        featureList: [
          'MacBook notch island for music, timers and notices',
          'Spotify and Apple Music control with no logins or extensions',
          'Focus timers',
          'Battery, download, calendar, Bluetooth and clipboard notices',
          'File shelf',
          'Typed Kiki chat on Basic and Pro',
          'Voice in and out with Kiki on Pro',
          'Asks before moving Kiki to a newly connected monitor',
          'Local answers for earlier chats, folders, screenshots and appearance',
        ],
        offers: [
          { '@type': 'Offer', name: 'Basic monthly', price: BASIC_PRICE, priceCurrency: 'USD' },
          { '@type': 'Offer', name: 'Basic yearly', price: BASIC_YEARLY_PRICE, priceCurrency: 'USD' },
          { '@type': 'Offer', name: 'Pro monthly', price: PRO_PRICE, priceCurrency: 'USD' },
          { '@type': 'Offer', name: 'Pro yearly', price: PRO_YEARLY_PRICE, priceCurrency: 'USD' },
        ],
        publisher: { '@id': ORG_ID },
      },
    ],
  }
}

export function breadcrumbList(items: { name: string; path: string }[]) {
  return {
    '@context': 'https://schema.org',
    '@type': 'BreadcrumbList',
    itemListElement: items.map((item, i) => ({
      '@type': 'ListItem',
      position: i + 1,
      name: item.name,
      item: item.path === '/' ? SITE_URL : `${SITE_URL}${item.path}`,
    })),
  }
}

export function faqPage(items: FaqItem[]) {
  return {
    '@context': 'https://schema.org',
    '@type': 'FAQPage',
    mainEntity: items.map((item) => ({
      '@type': 'Question',
      name: item.question,
      acceptedAnswer: { '@type': 'Answer', text: item.text },
    })),
  }
}
