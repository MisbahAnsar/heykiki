import type { Metadata } from 'next'

/** Canonical public origin. The bare host heykiki.lol redirects here with a 308. */
export const SITE_URL = 'https://www.heykiki.lol'

export const OG_IMAGE = {
  url: '/og-heykiki.png',
  type: 'image/png',
  width: 1200,
  height: 630,
  alt: 'meet heykiki — a tiny ghost in your notch that runs your mac’s day.',
} as const

export function canonicalUrl(path: string): string {
  if (!path || path === '/') return SITE_URL
  return `${SITE_URL}${path.startsWith('/') ? path : `/${path}`}`
}

/** Per-page title, description, canonical and social tags. Always keeps the existing preview image. */
export function pageMetadata({
  title,
  description,
  path,
  absoluteTitle = false,
}: {
  title: string
  description: string
  path: string
  absoluteTitle?: boolean
}): Metadata {
  const url = canonicalUrl(path)
  return {
    title: absoluteTitle ? { absolute: title } : title,
    description,
    alternates: { canonical: url },
    openGraph: {
      title,
      description,
      url,
      siteName: 'HeyKiki',
      type: 'website',
      images: [OG_IMAGE],
    },
    twitter: {
      card: 'summary_large_image',
      title,
      description,
      images: [OG_IMAGE],
    },
  }
}
