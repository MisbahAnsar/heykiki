// Tiny user-agent helpers: bot detection and a coarse browser / OS / device class. No library, no fingerprinting:
// the raw user-agent string is never stored, only these few buckets.
import type { Device } from './types.ts'

const BOT = /bot|crawl|spider|slurp|headless|phantom|lighthouse|pagespeed|gtmetrix|pingdom|uptime|monitor|preview|facebookexternalhit|embedly|whatsapp|telegram|discord|skype|curl|wget|httpie|python|java\/|go-http|libwww|okhttp|axios|node-fetch|undici|postman|insomnia|scrapy|selenium|puppeteer|playwright|vercel|netlify|github|cloudflare|datadog|newrelic|chrome-lighthouse|ahrefs|semrush|mj12|dotbot|bingpreview|petalbot|gptbot|claude-user|claude-web|anthropic-ai|perplexity|bytespider/i

/** True when the request is (probably) not a person: empty or very short UA, or a known bot / tool / preview fetcher. */
export function isBot(ua: string | null | undefined): boolean {
  if (!ua) return true
  const s = ua.trim()
  if (s.length < 20) return true
  return BOT.test(s)
}

export type UaInfo = { browser: string; os: string; device: Device }

export function parseUa(ua: string | null | undefined): UaInfo {
  const s = ua ?? ''
  let browser = 'Other'
  if (/edg(e|a|ios)?\//i.test(s)) browser = 'Edge'
  else if (/opr\/|opera/i.test(s)) browser = 'Opera'
  else if (/samsungbrowser/i.test(s)) browser = 'Samsung Internet'
  else if (/firefox|fxios/i.test(s)) browser = 'Firefox'
  else if (/brave/i.test(s)) browser = 'Brave'
  else if (/chrome|crios|chromium/i.test(s)) browser = 'Chrome'
  else if (/safari/i.test(s) && /version\//i.test(s)) browser = 'Safari'
  else if (/safari/i.test(s)) browser = 'Safari'

  let os = 'Other'
  if (/iphone|ipad|ipod/i.test(s)) os = 'iOS'
  else if (/android/i.test(s)) os = 'Android'
  else if (/windows/i.test(s)) os = 'Windows'
  else if (/cros/i.test(s)) os = 'ChromeOS'
  else if (/mac os x|macintosh/i.test(s)) os = 'macOS'
  else if (/linux|x11/i.test(s)) os = 'Linux'

  let device: Device = 'desktop'
  if (/ipad|tablet|kindle|silk/i.test(s) || (/android/i.test(s) && !/mobile/i.test(s))) device = 'tablet'
  else if (/mobi|iphone|ipod|android.*mobile|windows phone/i.test(s)) device = 'mobile'
  return { browser, os, device }
}
