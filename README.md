# HeyKiki

A tiny ghost in your MacBook notch that runs your Mac's day. HeyKiki wraps the notch with a black
"Island" that grows on hover and shows your music, timers and the small things your Mac wants to tell
you. Kiki, the ghost, can also act on voice requests, on-device.

> **Naming:** the app is **HeyKiki** (`HeyKiki.app`, bundle id `lol.heykiki.app`, URL scheme `heykiki://`).
> It was called Nudge before launch; on first launch HeyKiki copies settings and files from the old
> `com.misbah.nudge` identity once, without deleting them. Swift targets and some type names still
> say `Nudge` internally (`Sources/Nudge`, `NudgeCore`); that is not user-visible.

Native SwiftUI + AppKit. Apple silicon Macs (M1 or later), macOS 14 or later. Intel Macs are not
supported. Distributed straight from the website (not the Mac App Store, whose sandbox would block
the Automation/Accessibility access it uses). The download is signed and notarized by Apple.

## The Island (Basic and Pro)

The Island shows once a Basic or Pro licence key is active. Its activities:

| Feature | Default | Notes |
|---|---|---|
| **Music**: Spotify desktop app | on | Artwork, progress, play/pause/skip via Spotify's AppleScript. Never launches Spotify. |
| **Music**: Spotify Web in Brave | on | Reads the open.spotify.com tab in Brave. No extension, no Spotify login. Controls use Brave's "Allow JavaScript from Apple Events" if on, otherwise media keys (needs Accessibility). |
| **Focus timer** | on | 25/5 or custom, from the Island or the menu bar. Outranks music; music keeps playing. |
| **Battery** | on | Charger in/out, and once at 20% and 10%. Event-driven, no polling. |
| **Downloads** | on | A notice when a file finishes in ~/Downloads; click to reveal in Finder. |
| **Clipboard clips** | on | Short notice after a copy. Skips password-manager copies and secret-looking text. |
| **Calendar** | on (after you allow Calendars) | Next meeting in the expanded island (title, "in 12 min"), a heads-up 1/5/10/15 min before (set in Settings) with a live countdown, a "starting now" notice, and Join for Meet/Zoom/Teams links. Skips all-day, cancelled and declined events. |
| **Bluetooth** | on (after you allow Bluetooth) | Notice when AirPods or other devices connect/disconnect, with battery (e.g. "L 80% R 75%") when macOS reports it. |
| **Volume HUD** | on | Shows volume and mute in the notch, for the volume keys and any other change. macOS still shows its own volume popup too. |

Also: a 5-step **welcome tour** (reopen from the menu bar › Welcome Tour…), and **Settings** with
General, Notch, Activities, Music, Kiki voice, Hands-free, Permissions, Pro, Rules, Ask Kiki and About. On notch-less displays the Island becomes a
floating capsule under the menu bar. The app is a menu-bar accessory (no Dock icon).

**Kiki actions** (typed, or by voice with Pro; hold ⌃Space or use the mic button in the Island): ask
anything; explain selected text or what you copied; summarize a folder you pick (read-only); diagnose an
error (optionally writes a draft `KIKI_FIX.md` only after you approve the diff); point at a control in the
app in front ("where's the export button?"); remember people and projects; add events to Calendar and
draft emails in Mail; quick-capture to Reminders and Notes. Simple requests use Apple's on-device model
(Apple Intelligence, macOS 26+); the rest go to heykiki.lol. Nothing else (shell commands,
deleting/editing files) is implemented; a validator rejects it.

## Permissions (asked only when you tap Allow or turn a feature on)

| Permission | Why |
|---|---|
| Automation › Spotify | Read what's playing and send play/pause/skip. |
| Automation › Apple Music | Read and control the Music app. |
| Automation › Brave Browser | Read the open.spotify.com tab title (and click the player buttons if Brave's JS setting is on). |
| Automation › Mail, Notes, Reminders | Draft emails in Mail, and save the notes and reminders you ask Kiki to capture. Only when you ask; a draft is never sent by itself. |
| Accessibility (optional) | Media keys for the web player, reading selected text, pointing at controls, and typing/replacing text when you ask. Apps that don't expose their selection (browsers, Electron) get one ⌘C, only when you ask Kiki to work on your selection, and your clipboard is put back. |
| Microphone + Speech Recognition (optional) | Only while listening (hold ⌃Space, or hands-free "Hey Kiki" when you turn it on). Transcribed on the Mac, never recorded. |
| Notifications | A banner when a timer ends or an agent needs you. |
| Downloads folder | File names of finished downloads. |
| Calendars | Only when the Calendar activity is on, or when you ask Kiki to add an event. |
| Bluetooth | Only when the Bluetooth activity is on. |

The Permissions screen shows each one with a plain-English reason, a live status and an Allow button
(or a link to System Settings if you said no before). Screen Recording is never needed by the app.

## Build, run, test

Xcode Command Line Tools are enough (no full Xcode).

```bash
./scripts/build-app.sh                       # release build -> build/HeyKiki.app (signed with a local identity)
./scripts/run.sh                             # (re)launch build/HeyKiki.app; passes vars from .env if present
swift run NudgeSelfTest                      # self-tests (15,382 passing)
./scripts/smoke-test.sh                      # visual smoke test -> screenshots/ (git-ignored)
```

`scripts/signing-identity.sh` creates a self-signed "HeyKiki Local Signing" identity once, so permission
grants survive rebuilds on this Mac. Public downloads are Developer ID signed and notarized by Apple
(`scripts/release.sh`). Optional settings go in `.env` (copy `.env.example`; `.env` is git-ignored).

## Website (`website/`)

Next.js 15 + Tailwind 4 landing page, Google sign-in (Supabase) and `/account`, for heykiki.lol (hero, features, Kiki Pro, pricing, FAQ, privacy, terms, refunds) plus the small server the app talks to (`/api/speak` for Kiki's voice, `/api/license/*` for Pro licence keys). Server settings go in `website/.env.local` (see `website/.env.example`).

```bash
cd website
npm install
npm run dev      # http://localhost:3000
npm run build    # production build
```

The download buttons serve `website/public/downloads/HeyKiki.dmg` (Apple silicon only, signed and
notarized). Replace that file from `scripts/release.sh` for each release. Auto-updates use Sparkle
and `website/public/appcast.xml`.

## Project layout

```
Sources/NudgeCore/      UI-free logic: models, arbiter, geometry, parsing, AI action validation, config
Sources/Nudge/          the app: App/ Window/ Island/ Media/ Activities/ AI/ Pro/ Onboarding/ Preferences/ Design/ Support/
Sources/NudgeSelfTest/  dependency-free test runner
Resources/              Info.plist (bundle id lol.heykiki.app), menu bar icons
scripts/                build, run, signing, smoke and activity tests, icon generator
docs/                   PLAN.md (stages/architecture), TECHNICAL.md (detailed engineering notes)
website/                Next.js site
supabase/migrations/    SQL for the accounts database (run in Supabase's SQL editor)
```

## Privacy

The app runs on your Mac: no account, no analytics. On-device requests stay on the Mac. What leaves it,
all to heykiki.lol unless noted:

- a question the on-device model can't answer goes to `/api/chat`, which asks OpenAI (with the selected text,
  only when you ask about it; a web look-up also gets a rough location from your internet address);
- Pro's voice: the sentence Kiki is about to say goes to `/api/speak` (Cartesia; not stored);
- the licence key and Mac name, checked with Dodo Payments about daily (works offline for 7 days);
- an optional album-artwork lookup (Apple's public iTunes Search API, title + artist only; can be turned off
  in Settings › Music);
- an optional OpenAI-compatible provider you configure yourself; it is off by default, needs an explicit
  "allow sending task context" switch, and keeps its key in the Keychain.

Kiki's memory (clipboard clips, chat history, focus log, promises, people) stays in
`~/Library/Application Support/HeyKiki/pro`. The public wording is on the website's privacy page.

## Plans: Basic ($9/month) and Pro ($14.99/month, 7-day free trial at checkout)

Built and self-tested; see `docs/DODO.md` for payments and `docs/ACCOUNTS.md` for the sign-in plan.
Yearly prices: Basic $86, Pro $144. Exact limits live in `website/lib/limits.ts` (`DEFAULT_LIMITS`) and
`Sources/NudgeCore/Plan.swift`: Basic 80 chats a day / 1,500 a month and no voice; Pro 250 a day / 3,000 a
month and 2,000 voice characters a day / 35,000 a month; trial 60 chats a day / 420 in total and 1,500
voice characters a day / 10,000 in total.

- **Basic:** the Island, the command panel, typed chat, smart actions, Spotify/Apple Music, timers, notes,
  reminders, browser tabs and selected text.
- **Pro:** everything in Basic, plus the features below.
- **Kiki talks back:** ask her anything (spoken or typed) and she answers in a few sentences, out loud when you spoke the question,
  and follow-ups work ("and Spain?"). Simple requests run on Apple's on-device model and don't count toward a limit; the rest go
  to the server. If the voice server can't be reached she stays quiet and says so; the app never switches to a different voice.
- **Kiki's voice** (Cartesia, via our server so no key ships in the app) and a first-launch introduction. Voice in and out is Pro;
  the server enforces the limits above and over a limit she stays quiet while the answer is still shown as text.
- **Spoken alerts** (meetings, finished timers, low battery, downloads), **morning brief and daily recap**,
  **pre-meeting briefs and promise reminders**.
- **Clipboard memory by voice**, **quick capture** to Reminders/Notes (done right away; reminders pop up in the notch when due; optional confirmation), **voice-drafted replies**
  (approve to copy; nothing is ever sent), **deep work / wind-down modes**, **focus streaks and coaching**.
- **Acts on your text:** "type hello world" or "paste that into the box" types into the field you were using (⌘V, never Return, your clipboard is put back); "make this more polite", "translate this to Hindi", "fix the grammar", "write a commit message for what I copied" rewrite what you selected (replacing it in place only after you approve; ⌘Z undoes it); "copy that", "say that again" and "make that shorter" refer to Kiki's last answer. Code answers stay on screen and she says one sentence. "Set a timer for 10 minutes" starts the focus timer.
- **Always allow:** Kiki asks with an Allow card before changing anything (reminders/notes, copying a result, replacing your text; writing files and cloud sending always ask). Each card has an "Always allow" button, and Settings › Pro lists the switches.
- **Smarter understanding:** typed or spoken, Kiki understands number words ("in one minute"), many phrasings, and rephrased requests via an on-device classifier that picks from a fixed list of intents (we validate its answer). Drafts are built from what you say, and keep your times exact ("3 p.m." never becomes "3 a.m.").
- **Licence keys:** buy on the website, get a key by email, paste it in the welcome tour or Settings › Pro. The app re-checks it
  about daily and works offline for 7 days. Without an active key nothing unlocks. The 7-day free trial is
  Dodo's (card required at checkout); the app has no trial of its own. Without a plan you can still hear Kiki's introduction
  and the "Hear Kiki" preview.

See `RELEASING.md` for shipping a Developer ID / notarized build and the Sparkle appcast.

## Not yet verified by hand

Live AirPods connect/disconnect notices, the Join button on a real Meet/Zoom event, and the volume HUD
with the hardware volume keys were built and self-tested but still need a manual check.

## Credits

See [CREDITS.md](CREDITS.md) and [website/CREDITS.md](website/CREDITS.md). The website's sky images are
based on "Clouds Above a Meadow" by Andriy Nestruiev (Pexels License); the app itself uses no background image. The website self-hosts **General Sans**
(ITF Free Font License), which doesn't allow redistributing the font files: fine in this private repo,
but remove `website/app/fonts` (or re-download from Fontshare) before making the repo public.

© 2026 Misbah Ansari
