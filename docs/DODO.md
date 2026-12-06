# Dodo Payments: how HeyKiki Pro payments work, what to set up, what I need

Last updated 19 Nov 2026. Everything marked **(docs)** comes from docs.dodopayments.com as read on that date;
**(tested)** means I ran it against a local mock of Dodo's licence endpoints, not against Dodo itself;
**(not yet tested)** needs your Dodo test-mode account.

## 1. The model

The website takes the payment. The app only ever needs a **licence key**.

```
 customer ──pays──► Dodo checkout (heykiki.lol button) ──► Dodo emails the licence key
                                                                │
 HeyKiki app  ◄── customer pastes key in Settings › Pro ◄───────┘
   │  POST /api/license/activate   (key + Mac name)                     ← HeyKiki server (website/app/api/license)
   │                                   └──► Dodo POST /licenses/activate    (public endpoint, no API key)
   │  POST /api/license/validate   (key + activation id), about once a day
   │  voice requests carry the key in headers; the server re-validates (cached 5 min)
```

- Dodo's subscription state drives the key **(docs)**: `subscription.active` creates the key (no expiry);
  `on_hold`, `paused`, `cancelled`, `expired` disable it; `past_due` keeps it active during the grace period;
  `renewed` changes nothing; `plan_changed` replaces it; `refund.succeeded` (one-time) disables it.
- Disabled key ⇒ `/licenses/validate` returns `valid: false` ⇒ the app removes Pro within ~24 h (or at once if
  you press re-check). Network trouble never removes Pro: the app keeps working for 7 days offline.
- The licence endpoints are **public: no API key is needed or shipped** **(docs)**. Test mode uses
  `https://test.dodopayments.com`, live uses `https://live.dodopayments.com` **(docs)**. Test keys/products/webhooks
  and live ones are completely separate **(docs)**.
- The 7-day free trial is Dodo's, at checkout (card required). The app has no trial of its own: no key, no Pro.

## 2. What is already built

| Piece | Where | Status |
|---|---|---|
| Licence logic (record, 24 h re-check, 7-day offline grace, error mapping) | `Sources/NudgeCore/ProLicense.swift` | **(tested)** self-test checks |
| Activate / re-check / deactivate in the app, key kept in a private file (`~/Library/Application Support/HeyKiki/license.json`, mode 600; not the Keychain, whose permission dialog froze the app at launch after rebuilds) | `Sources/Nudge/Pro/LicenseManager.swift` | **(tested)** against the mock: good key, wrong key (404), inactive (403), limit reached (422), revoked on re-check, offline grace, deactivate frees the slot |
| Settings › Pro licence card | `Sources/Nudge/Pro/ProTab.swift` | **(tested)**, screenshots taken |
| Server routes `/api/license/activate`, `/validate`, `/deactivate` | `website/app/api/license/*`, `website/lib/dodo.ts` | **(tested)** against the mock and against `test.dodopayments.com` with a fake key (it answers 404 for activate, `valid:false` for validate) |
| Voice server checks the key | `website/lib/entitlement.ts` | **(tested)**: bad key ⇒ 402, no key ⇒ allowed (free-user previews only) |
| `DODO_MODE=test|live` switch | `website/lib/dodo.ts` | **(tested)** |
| Price $9.99, Terms / Privacy / Refunds pages | `website/` | built; refund wording needs your OK (see §6) |

Not built yet: the checkout link, a "thank you" page that shows the key after purchase, webhooks, accounts
(see `docs/ACCOUNTS.md`).

## 3. Your test-mode setup (as of 20 Nov 2026)

What I could see from the public checkout page (I did not buy anything):

| Item | Value |
|---|---|
| Product | `HeyKiki Pro`, id `pdt_0NsIwL9xD93J1EAuwUbh5` (test mode) |
| Payment link | `https://test.checkout.dodopayments.com/buy/pdt_0NsIwL9xD93J1EAuwUbh5?quantity=1` (now used by the site's "get pro" button) |
| Entitlement | the checkout lists **1 entitlement: License Key** ✔ |
| Price shown | India visitors see **₹970.06/mo (GST ₹147.97 included)**, i.e. $9.99 converted, tax inclusive. Customers pay in their local currency ("Pay in INR") |
| Trial | **"7 days free trial, then …/mo"**, total due today ₹0.00 |
| Merchant of record | the checkout says Dodo is the "online reseller & Merchant of Record" (now stated in Terms/Privacy) |

### Check these in the dashboard

1. **Entitlements › your License Key entitlement:** Activations Limit = **2**; License Length = **No expiration**; Fulfillment = Automatic;
   Activation Message e.g. `Open HeyKiki, go to Settings › Pro, paste this key and press Activate.`
2. **Product › Pricing:** confirm the price is **tax inclusive** ($9.99 includes GST). The checkout already says "sales tax incl.".
3. **Product › Trial:** 7 days, **"Start the trial without a card" unticked**, so the trial needs a card and is charged on day 8
   unless cancelled. **Decision made (20 Nov): this is the only trial.** The app no longer has its own trial.
4. **Payment link › Redirect URL:** see §3a.

### 3a. What to put in "Redirect URL"

The redirect URL is where Dodo sends the customer after paying, with `status`, `email` and `license_key` in the address.
I built that page: `/thanks` (shows the key with a Copy button and the steps).

- **For your first test (website not deployed yet):** leave it **empty**. Dodo shows its own success page and emails the key.
- **Once the site is live:** enter `heykiki.lol/thanks` (the field already shows `https://`, so type only `heykiki.lol/thanks`).
- Do **not** use `localhost`: the field forces `https://`.

### Where you get a test licence key

1. Open the payment link, use a **test card** `4242 4242 4242 4242`, expiry `06/32`, CVV `123`, and an email you control
   (test mode sends a real email with a `[TEST MODE]` subject).
2. The key arrives **in that email** (and on the redirect page once it is set up). You can also see it in the dashboard
   under **Sales › License Keys** (test mode) **(docs)**.
3. Paste it to me (or into Settings › Pro).

The purchase has to be made by you: I'm not allowed to enter card details or complete a payment for you.

### 3b. Manual cancel and refund (what you do when someone emails)

Per your decision, customers email `misbaansari444@gmail.com` (temporary) to cancel or get a refund.

- **Cancel:** Dodo dashboard › Subscriptions › find by customer email › cancel. The key is disabled when the subscription ends **(docs)**.
- **Refund:** Dodo dashboard › Payments › find the payment › refund. A refund disables the key **(docs)**.
- Reply to the customer to confirm. The app turns Pro off within about a day.

## 4. How to test it properly (test mode)

Test card **(docs)**: `4242 4242 4242 4242`, any expiry up to 06/32, CVV `123`. Declined / renewal-failure card:
`4000000000000341` (set via the customer portal, then move `next_billing_date` a minute ahead with the Update
Subscription API) **(docs)**. Test emails go to real addresses with a `[TEST MODE]` subject, max 100/week **(docs)**,
so use an address you control. Test subscriptions keep renewing until cancelled **(docs)**: cancel them afterwards.

Checklist (I'll run the app side; you do the purchase steps):

1. Buy with the test card ⇒ key email arrives, and the `/thanks` page shows it.
2. Paste into Settings › Pro ⇒ "Pro active", licence card shows `••••1234` and your email.
3. Hear Kiki ⇒ voice works with the key attached (server logs a validate call).
4. Second Mac or a second activation beyond the limit ⇒ "already active on the maximum number of Macs".
5. Deactivate on this Mac ⇒ slot freed; activate again works.
6. Cancel the subscription in the Dodo dashboard ⇒ press re-check in the app (or wait ≤24 h) ⇒ Pro turns off,
   the Mac goes back to the free plan.
7. Failed renewal (decline card) ⇒ `on_hold` ⇒ key disabled ⇒ app turns Pro off; fix payment ⇒ key re-enabled ⇒ works.
8. Refund in the dashboard ⇒ key disabled ⇒ app turns Pro off.
9. Turn Wi-Fi off for a day-old key ⇒ Pro keeps working (7-day grace).
10. Paste a wrong key / a key from another product ⇒ clear message, nothing changes.

## 5. What I need from you

| Need | Why | Status |
|---|---|---|
| Test payment link / product id | Buy button | **received**, wired |
| Activation limit | Dashboard | **2** wanted. **The test key you sent accepted only one Mac (a second activation was rejected), so that key was issued with a limit of 1.** Change the entitlement, then make a new test purchase to confirm 2 |
| One **test-mode licence key** | To run steps 2–10 below against real Dodo | **received 20 Nov; activate, validate, limit and deactivate verified against real Dodo test mode** |
| Trial decision | Copy and product settings | **done: Dodo's trial only** |
| Test **API key** (`dodo_test_…`) from Developer › API Keys (test mode) | Only for webhooks / server-created checkout sessions | later; put it in `.env.local`, never in chat |
| **Webhook signing secret** and a public HTTPS URL | Only when we store purchases (accounts) | later |
| Vercel project with the env vars below | Deploy | before launch |

Environment variables (Vercel and `website/.env.local`):

| Variable | Value |
|---|---|
| `DODO_MODE` | unset or `live` in production; `test` only locally |
| `NEXT_PUBLIC_PRO_CHECKOUT_URL` | full live URL `https://checkout.dodopayments.com/buy/pdt_0Ns1MTt5XGrsmK02e81s3?quantity=1` (a bare `pdt_…` id also works) |
| `NEXT_PUBLIC_DODO_PRODUCT_ID` | optional; defaults to `pdt_0Ns1MTt5XGrsmK02e81s3` |
| `CARTESIA_API_KEY`, `CARTESIA_VOICE_ID` | Kiki's voice |
| `ALLOW_UNLICENSED_VOICE` | leave unset (free-user previews allowed) |
| later: `DODO_PAYMENTS_API_KEY`, `DODO_PAYMENTS_WEBHOOK_KEY` | webhooks / sessions |

The app points at `https://www.heykiki.lol` by default (`heykiki.lol` redirects there). For local testing set `HEYKIKI_ENV=development`
(or `HEYKIKI_VOICE_URL=http://localhost:3000/api/speak`). Licence checks use the same host.

## 6. Webhooks (later, with accounts)

Not needed for licence checking (the app asks Dodo directly). They matter when we want a database of who is Pro.
Setup **(docs)**: Developer › Webhooks › Add endpoint `https://heykiki.lol/api/webhooks/dodo`, subscribe to
`subscription.active`, `subscription.renewed`, `subscription.on_hold`, `subscription.cancelled`,
`subscription.expired`, `subscription.plan_changed`, `payment.succeeded`, `refund.succeeded` and the
`entitlement_grant.*` events. Rules from the docs: verify the `webhook-signature` (HMAC-SHA256 over
`id.timestamp.body`, reject timestamps > 5 min off), reply 200 fast, **store `webhook-id` to ignore duplicates**,
and expect out-of-order events (use `timestamp`). Retries run up to 8 times over ~28 h.

## 7. Going live

Live product id: `pdt_0Ns1MTt5XGrsmK02e81s3`.
Live payment link: `https://checkout.dodopayments.com/buy/pdt_0Ns1MTt5XGrsmK02e81s3?quantity=1`.
Redirect URL after checkout: `heykiki.lol/thanks` (the Dodo field already shows `https://`, so type only `heykiki.lol/thanks`).

1. Dodo account verification passes (live payments and payouts need it **(docs)**).
2. Copy the product to live mode (the entitlement is created again in live) **(docs)**.
3. Wire the live payment link: set `NEXT_PUBLIC_PRO_CHECKOUT_URL` to the full live URL above (or the bare product id). Optional: `NEXT_PUBLIC_DODO_PRODUCT_ID=pdt_0Ns1MTt5XGrsmK02e81s3`. Set `DODO_MODE=live` or leave it unset in Vercel. Do **not** add a Dodo API key: licence activate/validate/deactivate are public.
4. Test keys do not work on live and vice versa **(docs)**. Do one real purchase with your own card, check
   every step in §4, then refund it.

### Live dashboard checklist

- **License Key entitlement** attached to the live product: **2 activations**, **no expiration**, **automatic fulfilment**.
- **Trial:** 7 days, **card required** ("Start the trial without a card" unticked). First charge on day 8 unless cancelled.
- **Price:** $9.99 a month, tax inclusive.
- **Payment link › Redirect URL:** `heykiki.lol/thanks`.

## 8. Decisions and limits you should know

- **One trial only (Dodo's).** The app has no trial: without a licence key Pro features are locked, and the key comes
  from the Dodo purchase (a trial purchase already issues a working key; the key you tested validates as valid).
  Free users can still hear Kiki's introduction and the "Hear Kiki" preview (a few sentences of cloud voice).
  A card is needed to start the trial, so Dodo's trial is harder to abuse than a local one.
- **Voice allowances (22 Nov decision):** Kiki's voice only, no Mac-voice fallback.
  Free app (just downloaded): **5,000 characters a month**, resets on the 1st. Trial (the user entered their details at Dodo
  checkout and has a key): **20,000 characters** for the 7 days. Paid: unlimited. The app cannot ask Dodo "is this key in its
  trial?", so it treats the first 7 days after the key is first activated on that Mac as the trial, counted per key fingerprint.
  These are **soft, local limits**: deleting `~/Library/Application Support/HeyKiki/pro/*.json` resets them. Real enforcement
  needs the server counting per licence/account in the database (Supabase phase). The server still limits each request to
  600 characters and about 20 requests a minute per IP.
- **Cartesia plan:** make sure the account that holds the 8M credits includes the **commercial use license** (their pricing
  page lists it from the Pro plan up), since HeyKiki Pro is a paid product.
- **Unlicensed voice stays open** (it powers the free intro and "Hear Kiki" preview), so anyone can call the voice route
  without a key. It is rate-limited (about 20/min/IP, in memory) and capped at 600 characters per request. With 8M credits a
  month this is low risk; accounts later allow turning it off (`ALLOW_UNLICENSED_VOICE=0`).
- **Revocation is not instant:** up to 24 h after a cancel/refund (the app asks once a day). Voice stops earlier,
  because the server re-validates every 5 minutes.
- **Offline grace 7 days; server outage never punishes a payer** (the server accepts the request if Dodo can't be reached).
- **Keys are case-sensitive and sit in a private file (mode 600)**; the app never shows the full key again. An older build kept it in the Keychain; that item is migrated once, in the background.
- **The key appears in the return URL** (that is how Dodo delivers it **(docs)**), so it can end up in browser history.
- **In-memory rate limits** reset on every serverless restart. Fine for launch; move to a shared store (Upstash) before real traffic.
- **Refund policy wording is mine:** "email within 7 days of a payment and we refund it" (cancel and refund both by email to
  the temporary address). Confirm or change `website/app/refunds/page.tsx`, `terms/page.tsx` and the FAQ.
- **Support email is temporary** (`CONTACT_EMAIL` in `website/lib/site.ts`): change it everywhere with that one constant.
