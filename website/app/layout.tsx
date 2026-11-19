import type { Metadata, Viewport } from 'next'
import localFont from 'next/font/local'
import { Instrument_Serif, Geist_Mono } from 'next/font/google'
import './globals.css'

// General Sans by Indian Type Foundry (Fontshare, ITF Free Font License) — self-hosted.
const generalSans = localFont({
  src: './fonts/GeneralSans-Variable.woff2',
  weight: '200 700',
  variable: '--font-general',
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
    'HeyKiki turns your MacBook notch into a Dynamic Island for music, timers, downloads, meetings and more — plus Kiki, a voice companion that talks back. Free for the notch, Pro for $9.99/month.',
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
    <html lang="en" className={`${generalSans.variable} ${instrument.variable} ${geistMono.variable}`}>
      <body>{children}</body>
    </html>
  )
}
