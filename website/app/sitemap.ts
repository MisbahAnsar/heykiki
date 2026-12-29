import type { MetadataRoute } from 'next'
import { SITE_URL } from '@/lib/seo'

/** Fixed dates only — never `new Date()` on each build. */
const LAUNCH = new Date('2026-12-28')
const SEO_PAGES = new Date('2026-12-29')

export default function sitemap(): MetadataRoute.Sitemap {
  return [
    { url: SITE_URL, lastModified: LAUNCH, changeFrequency: 'weekly', priority: 1 },
    { url: `${SITE_URL}/features`, lastModified: SEO_PAGES, changeFrequency: 'monthly', priority: 0.9 },
    { url: `${SITE_URL}/pricing`, lastModified: SEO_PAGES, changeFrequency: 'monthly', priority: 0.9 },
    { url: `${SITE_URL}/faq`, lastModified: SEO_PAGES, changeFrequency: 'monthly', priority: 0.8 },
    { url: `${SITE_URL}/changelog`, lastModified: LAUNCH, changeFrequency: 'monthly', priority: 0.6 },
    { url: `${SITE_URL}/compare`, lastModified: SEO_PAGES, changeFrequency: 'monthly', priority: 0.6 },
    { url: `${SITE_URL}/privacy`, lastModified: new Date('2026-12-16'), changeFrequency: 'yearly', priority: 0.4 },
    { url: `${SITE_URL}/terms`, lastModified: new Date('2026-12-16'), changeFrequency: 'yearly', priority: 0.4 },
    { url: `${SITE_URL}/refunds`, lastModified: new Date('2026-12-09'), changeFrequency: 'yearly', priority: 0.4 },
  ]
}
