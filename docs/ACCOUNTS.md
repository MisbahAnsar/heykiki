# Sign-in and accounts: plan (nothing built yet)

Goal: know who your users are and who is Pro (counts, emails, plans), and let the app sign in through the
browser. The free app must keep working **without** an account (the privacy page promises that).

## 1. What you described

- Website sign-in that stores the user (email) for analytics and Pro status.
- App sign-in: the app opens the browser, the user picks their email there, and the app is signed in.
- Payments stay on the website; the app only needs to know "Pro or not".

## 2. Proposed design

**Website:** "Sign in with Google" (and email magic link as a fallback) ⇒ `/account` page: plan (free / trial / Pro),
licence key(s), download link, manage/cancel subscription link, "delete my account".

**App sign-in (browser hand-off, PKCE):**
1. App creates a random `verifier`, sends its hash (`challenge`) and a `state`; opens
   `https://heykiki.lol/app-auth?challenge=…&state=…` in the default browser.
2. User signs in (or is already signed in) and presses "Open HeyKiki".
3. Site redirects to `heykiki://auth?code=<one-time code>&state=…` (the app already owns the `heykiki://` scheme).
4. App checks `state`, posts `code` + `verifier` to `/api/app/token`, gets an **app session token**
   (revocable, stored in the Keychain). The one-time code lives 60 s and works once; PKCE means a hijacked
   `heykiki://` link is useless without the verifier.
5. The app shows "Signed in as you@…" and can ask the server for its entitlement with that token.

**Pro status:** Dodo webhooks write purchases into our database (customer, subscription status, licence key).
Signed-in users get Pro automatically without pasting a key. The paste-a-key flow stays as a fallback and for
people who bought with a different email (they can "claim" a key on `/account`).

**Server-side checks:** accounts let the voice route stop accepting unlicensed requests.

## 3. Stack decision (21 Nov 2026): Supabase

Chosen: **Supabase** (Google sign-in + Postgres) with Next.js on Vercel. MongoDB was considered; Supabase wins because the
questions you care about (users, plans, who is Pro) are relational, sign-in/sessions/user list come built in, and row-level
security keeps access rules in the database instead of only in our code.

### What the Free plan gives us (from supabase.com/pricing, 21 Nov 2026)

| Free plan | Note |
|---|---|
| 50,000 monthly active users, unlimited total users | far more than we need |
| 500 MB database, 5 GB egress, 2 active projects | plenty for users, subscriptions, licences |
| Social OAuth (Google) included | no extra cost |
| **Pauses after 1 week of inactivity** | if nobody signs in for a week, sign-in stops until you resume it in the dashboard. Fix before launch: Pro plan ($25/mo) or a daily keep-alive request |
| No automatic backups | Pro has 7-day daily backups. Take backups before launch |
| Custom domain is a **paid add-on ($10/mo)**, not on Free | see the next section |

### "Will the Google account chooser show HeyKiki?" (checked in Supabase's Google docs)

- **Consent screen: yes, on the Free plan.** In Google Cloud › Google Auth Platform › **Branding** you set app name
  "HeyKiki", logo, home page, privacy and terms links. Supabase's docs say branding and verification "show a logo and name
  instead of the Supabase project ID in the consent screen". Google must verify the brand (a few business days, free) and
  usually wants you to prove you own `heykiki.lol` (Google Search Console).
- **Without a custom domain, users still see `<project-id>.supabase.co`** in places (Supabase's own docs say so). Removing
  that completely needs the **$10/mo custom domain** (e.g. `auth.heykiki.lol`) on a paid plan.
- **Free workaround:** use **Google's own "Sign in with Google" button / One Tap** on heykiki.lol and pass the result to Supabase
  (`signInWithIdToken`, documented). That popup is tied to our site and app name rather than the Supabase URL, and costs nothing.
  I recommend this for the website and the app hand-off page.
- I have **not** seen the live account-chooser text (needs your Google project); I'll show you screenshots once it is set up.

## 4. Database sketch

`users(id, email, name, created_at, last_seen_at, trial_started_at, marketing_ok)` ·
`subscriptions(id, user_id, dodo_customer_id, dodo_subscription_id, status, mode, updated_at)` ·
`licenses(id, user_id, key_hash, last4, status, activations, mode)` ·
`app_sessions(id, user_id, token_hash, device_name, created_at, revoked_at)` ·
`webhook_events(id, received_at)` (idempotency) · `events(user_id, type, at)` (signup, app_signin, purchase, cancel).
Every payment row carries `mode` = test/live so test data never mixes with real numbers.

## 5. Analytics you will get

Total users, new per day, trial starts, trial→paid, Pro count, churn, last seen, signed-in-in-app vs website only.
Start with SQL/table views in the database dashboard; a small password-gated `/admin` page can come later
(allow-list of your email).

## 6. Extra things to add now so they don't bite later

1. **Privacy/Terms update before launch of accounts** (what we store, why, deletion) and a real "delete account" button.
2. **Test vs live separation** (`mode` column, separate Dodo webhooks/keys).
3. **Webhook handler**: signature check, idempotency table, out-of-order safe (see `docs/DODO.md` §6).
4. **Shared rate limiter** (Upstash) for voice, licence and sign-in routes; Cloudflare Turnstile on sign-in.
5. **Spend guard** on the Cartesia voice (monthly cap/alert) and per-account voice quota.
6. **Email**: transactional sender (Resend) with SPF/DKIM on heykiki.lol so `hello@heykiki.lol` really delivers;
   Dodo already emails licence keys.
7. **Monitoring**: Sentry for the site/server, an uptime check on `/api/license/validate`.
8. **Backups** for the database and a written key-rotation checklist (Cartesia, Dodo, auth).
9. **Device limit** shown in `/account` (deactivate old Macs without opening the app).
10. **Notarization + Sparkle** (needs the $99 Apple Developer account) before any public download.
11. **Cookie/consent**: auth cookies are strictly necessary; no banner needed unless we add analytics cookies
    (prefer cookieless analytics such as Plausible).
12. **Support path**: one inbox, canned answers for "key didn't arrive / wrong email / move to new Mac".

## 7. What you have to do (and what I'll do)

**A. Supabase (about 10 minutes)**
1. Sign up at https://supabase.com/dashboard and create an organization (Free plan).
2. **New project**: name `heykiki`, a strong database password (save it), region closest to your users
   (for India: *Mumbai, ap-south-1*).
3. In **Project Settings › API** copy: the **Project URL**, the **anon / publishable key**, and the **service_role / secret key**.
   The secret key bypasses all security: never share it in chat or commit it. Put it only in `website/.env.local` and in Vercel.

**B. Google Cloud (about 20 minutes).** Do this in a **new** project, not the existing `KARES` one: the consent screen
(app name, logo) belongs to the project, so HeyKiki users would otherwise see KARES's settings.
1. Open https://console.cloud.google.com/, click the project picker at the top-left (it shows `KARES`), choose **New project**,
   name it `HeyKiki`, and make sure it is selected afterwards.
2. Open the **OAuth consent screen / Google Auth Platform** (left menu, or https://console.cloud.google.com/auth/overview) and
   click *Get started*: app name `HeyKiki`, your support email, **Audience: External**, contact email.
3. **Branding:** logo (square, at least 120×120 px), app home page `https://heykiki.lol`, privacy policy `https://heykiki.lol/privacy`,
   terms `https://heykiki.lol/terms`, authorized domain `heykiki.lol`. Save, then submit for verification when offered.
4. **Data Access:** add only `openid`, `.../auth/userinfo.email`, `.../auth/userinfo.profile`.
5. **Audience:** press *Publish app* (in "Testing" only 100 listed users can sign in).
6. **Create the client:** the **Credentials** page from your screenshot is the right place for this one step:
   *Create credentials › OAuth client ID › Web application* (or *Clients › Create client* in the new menu). Name it `HeyKiki web`.
   - Authorized JavaScript origins: `https://heykiki.lol` and `http://localhost:3000`
   - Authorized redirect URI: `https://narshdmruqsejihmulat.supabase.co/auth/v1/callback` (your Supabase project's callback; the
     same URL is shown in Supabase under *Authentication › Sign In / Providers › Google*)
7. Copy the **Client ID** and **Client Secret** into that Supabase Google provider page and enable it. Keep the secret out of chat.
8. If Google asks you to verify the domain: https://search.google.com/search-console (add `heykiki.lol`, add the DNS record).

**C. Domain and hosting**
1. Is `heykiki.lol` registered, and where? I need to know before we set redirect URLs.
2. Create a Vercel project from the GitHub repo (root directory `website`) at https://vercel.com/new and point the domain at it.
3. Add env vars in Vercel: `CARTESIA_*`, `DODO_MODE`, the three Supabase values, later the Dodo API key and webhook secret.

**D. Dodo (later in the webhook phase)**
- Test-mode API key and the webhook signing secret from Developer in the Dodo dashboard (see `docs/DODO.md` §5).

**What I will build (nothing is built yet):** the database tables with row-level security (SQL migration you paste into
Supabase's SQL editor), Google sign-in on the website, the `/account` page, the app browser hand-off (`/app-auth` →
`heykiki://auth`) with PKCE, the Dodo webhook that fills the tables, server-side checks, and tests for each.

| Decision still needed | |
|---|---|
| Is the app sign-in meant to replace pasting a key? (My plan: signed-in Pro users unlock automatically; the key stays as a fallback.) | design |
| Do we email users (marketing)? Needs an opt-in checkbox | `marketing_ok` |
| Email provider for our own emails (Resend suggested) | transactional email |

## 8. Phases (each ends with tests I run and show you)

1. **Website sign-in (built 23 Nov, tested up to Google's page):** `/login`, Google button, `/auth/callback`, `/account`, sign out, session
   middleware, `supabase/migrations/0001_profiles.sql` (profiles table + row-level security + auto-create trigger), privacy wording.
   Verified: pages render, `/account` redirects to `/login` when signed out, the button reaches Google with your client (no client error).
   **Not verified:** a real sign-in (I can't enter your Google password) and the SQL (you run it in Supabase's SQL editor).
2. Dodo webhooks into the database; `/account` shows plan and key; `/thanks` page.
3. App sign-in (PKCE hand-off), app shows signed-in email, token in the private file store.
4. Voice requests tied to the account/licence; turn on `ALLOW_UNLICENSED_VOICE=0` if wanted.
5. Admin view, monitoring, rate limiter upgrade, launch checklist.
