import type { Metadata, Viewport } from 'next'
import { Inter, Instrument_Serif, Geist_Mono } from 'next/font/google'
import './globals.css'
import { Analytics } from '@/components/Analytics'
import { SignInProvider } from '@/components/SignIn'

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

export const metadata: Metadata = {
  metadataBase: new URL('https://heykiki.lol'),
  title: {
    default: 'HeyKiki — a tiny ghost in your notch that runs your Mac’s day',
    template: '%s · HeyKiki',
  },
  description:
    'HeyKiki turns your MacBook notch into a Dynamic Island for music, timers, meetings and Claude Code — plus Kiki, a voice companion you can talk to. Free for the notch, Pro for $9.99/month.',
  openGraph: {
    title: 'HeyKiki — a tiny ghost in your notch',
    description: 'A Dynamic Island for your Mac. Music, timers, meetings and Kiki, a voice that talks back.',
    url: 'https://heykiki.lol',
    siteName: 'HeyKiki',
    type: 'website',
    images: [{ url: '/sky/hero.jpg', width: 2400, height: 1500, alt: 'A bright sky over green hills' }],
  },
  twitter: {
    card: 'summary_large_image',
    title: 'HeyKiki — a tiny ghost in your notch',
    description: 'A Dynamic Island for your Mac, with a voice that talks back.',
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
