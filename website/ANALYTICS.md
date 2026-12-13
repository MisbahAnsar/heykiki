# Website analytics (heykiki.lol only)

First-party, cookie-free analytics for the website plus a private owner dashboard. The macOS app collects nothing and never calls any of this.

## Turn it on (once)

1. **Database.** Supabase dashboard > SQL Editor > New query > paste `supabase/migrations/0002_analytics.sql` > Run. (Needs `0001_profiles.sql` first. Safe to run twice.)
2. **Environment variables** (hosting dashboard, e.g. Vercel > Project > Settings > Environment Variables, Production; then redeploy):
   - `SUPABASE_SECRET_KEY`: Supabase > Project Settings > API Keys > the **secret** key (`sb_secret_...`). Server only, never `NEXT_PUBLIC_`.
   - (already set for sign-in: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`)
3. Deploy. Open `https://www.heykiki.lol/admin` signed in as the Google account in `lib/analytics/allowlist.ts` (`OWNER_EMAIL`). Everyone else, including any other signed-in account, gets the normal 404. `ANALYTICS_ADMIN_EMAILS` is not read.

## What is collected

Page views (path without query string, referrer **domain** only, utm tags, device class, browser, OS, country from the host's header), clicks on elements marked `data-track="group:name"`, 25/50/75/100% scroll depth, visible time per page, javascript errors (e-mails and query strings removed), sign-in started / completed / sign-out. A random per-tab id lives in `sessionStorage` (no cookie). Unique visitors per day come from `sha256(daily random salt + IP + user-agent)` (16 hex chars); the salt is deleted after ~2 days. When someone is signed in, events carry their Supabase user id.

Never stored: IP address, user-agent string, query strings, form or page text, full referrer URLs. Nothing is recorded when the browser sends Do Not Track or Global Privacy Control, for bots, for the owner while signed in, or on `/analytics`. Events older than 180 days are deleted (`analytics_purge`).

## Adding a tracked element

Put `data-track="group:name"` on the link or button (lower-case letters, digits, `-`, `_`, `.`). Groups the dashboard understands: `download`, `checkout`, `nav`, `faq`, `external`, `contact`, `legal`, `copy`; `signin:*` / `signout:*` become sign-in / sign-out events. Mark a page section with `data-track-section="pricing"` to count "saw this section".

## Checks

`npm test` (pure logic: bot filter, UTM, session, allowlist, sanitiser, aggregation) and `npx tsc --noEmit -p . && npm run build`.
Local dev without a database: `next dev` uses an in-memory store (never in production builds) and a `hk-dev-user=<email>` cookie to simulate a signed-in user. The cookie only opens /admin when the email is `OWNER_EMAIL`.

## Remove it

Delete `app/analytics`, `app/api/analytics`, `app/api/collect`, `components/analytics`, `components/Analytics.tsx`, `lib/analytics`, remove `<Analytics />` from `app/layout.tsx`, the analytics parts of `middleware.ts`, the `data-track` attributes (harmless if left), and run the "remove" SQL at the bottom of the migration.
