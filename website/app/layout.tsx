import type { Metadata, Viewport } from 'next'
import { Inter, Instrument_Serif, Geist_Mono } from 'next/font/google'
import './globals.css'
import { Analytics } from '@/components/Analytics'
import { SignInProvider } from '@/components/SignIn'
import { OG_IMAGE, SITE_URL } from '@/lib/seo'

// Inter (SIL Open Font License) for body and headings. Its tight tracking and tall x-height stay close to the old
// look; next/font self-hosts the files at build time. Falls back to the system font (SF Pro on a Mac).
const inter = Inter({
  subsets: ['latin'],
  variable: '--font-inter',
  display: 'swap',
})

const instrument = Instrument_Serif({
  subsets: ['latin'],
  weight: '400',
  style: ['normal', 'italic'],
  variable: '--font-instrument',
  display: 'swap',
})

const geistMono = Geist_Mono({ subsets: ['latin'], variable: '--font-geist-mono', display: 'swap' })

const HOME_TITLE = 'HeyKiki - AI assistant and Dynamic Island for your Mac notch'
const HOME_DESCRIPTION =
  'HeyKiki is a macOS app for the MacBook notch on Apple silicon, with music, timers, meetings, a file shelf, typed AI chat, and voice with Kiki on Pro.'

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  applicationName: 'HeyKiki',
  title: {
    default: HOME_TITLE,
    template: '%s · HeyKiki',
  },
  description: HOME_DESCRIPTION,
  // No canonical here: a layout canonical is inherited by every page that does not set its own
  // (login, thanks, account, 404), which would point them at the homepage. Each public page sets its own.
  openGraph: {
    title: HOME_TITLE,
    description: HOME_DESCRIPTION,
    url: SITE_URL,
    siteName: 'HeyKiki',
    type: 'website',
    images: [OG_IMAGE],
  },
  twitter: {
    card: 'summary_large_image',
    title: HOME_TITLE,
    description: HOME_DESCRIPTION,
    images: [OG_IMAGE],
  },
  icons: { icon: '/favicon.svg' },
}

export const viewport: Viewport = { themeColor: '#ffffff' }

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${inter.variable} ${instrument.variable} ${geistMono.variable}`}>
      <body>
        <SignInProvider>
          {children}
        </SignInProvider>
        <Analytics />
      </body>
    </html>
  )
}
