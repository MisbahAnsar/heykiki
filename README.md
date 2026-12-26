# HeyKiki

HeyKiki is a macOS app that sits in the MacBook notch. A black Island grows on hover and shows music, a focus timer, and short notices from the Mac. Kiki, the ghost in the Island, can answer typed questions on Basic and Pro, and spoken questions on Pro.

The shipping name is **HeyKiki** (`HeyKiki.app`, bundle id `lol.heykiki.app`, URL scheme `heykiki://`). The project was called Nudge before launch. On first launch, HeyKiki copies settings and files from the old `com.misbah.nudge` identity once and leaves the old copies in place. Swift targets and some type names still say `Nudge` (`Sources/Nudge`, `NudgeCore`).

The app is native SwiftUI and AppKit. It runs on Apple silicon Macs (M1 or later) with macOS 14 or later. Intel Macs are not supported. Builds are distributed from the website, not the Mac App Store: the App Store sandbox would block the Automation and Accessibility access the app uses. Public downloads are Developer ID signed and notarized.

The Island appears after a Basic or Pro license key is active. Without a key, Kiki stays out of the notch. You can still hear her introduction and the **Hear Kiki** preview.

## Requirements

- Apple silicon Mac, macOS 14 or later
- Xcode Command Line Tools (full Xcode is not required)
- For the website: Node.js and npm

## The Island

These activities can show in the Island. Defaults are the factory settings in `Sources/NudgeCore/SettingsCatalog.swift`.

| Feature | Default | Notes |
|---|---|---|
| Spotify desktop | on | Artwork, progress, play, pause, and skip through Spotify's AppleScript. HeyKiki never launches Spotify. |
| Apple Music | on | Same controls for the Music app. Cover art can use the optional iTunes lookup. |
| Spotify Web in Brave | on | Reads the open.spotify.com tab. No extension and no Spotify login. Controls use Brave's "Allow JavaScript from Apple Events" when that is on; otherwise media keys, which need Accessibility. |
| Focus timer | on | 25/5 or a custom length, from the Island or the menu bar. The timer takes priority over music; music keeps playing. |
| Battery | on | Charger connected or disconnected, and once at 20% and 10%. Event-driven. |
| Downloads | on | A notice when a file finishes in `~/Downloads`. Click it to reveal the file in Finder. |
| Clipboard clips | on | A short notice after a copy. Password-manager copies and secret-looking text are skipped. |
| Calendar | on, after Calendar access is allowed | Next meeting in the expanded Island, a heads-up 1, 5, 10, or 15 minutes before (default 5), a live countdown, a "starting now" notice, and Join for Meet, Zoom, or Teams links. All-day, cancelled, and declined events are skipped. |
| Bluetooth | on, after Bluetooth access is allowed | A notice when AirPods or another device connects or disconnects, with battery when macOS reports it. |
| Volume HUD | off | When turned on, shows volume and mute in the notch. macOS still shows its own volume popup. |

A five-step welcome tour runs on first launch and can be reopened from the menu bar with **Welcome Tour…**. Settings has General, Notch, Activities, Music, Kiki voice, Hands-free, Permissions, Pro, Rules, Ask Kiki, and About.

On a display without a notch, Automatic style places a floating capsule under the menu bar. Settings › Notch can also pin the Island to the notch, float it, or dock it. **Show in Dock** is on by default; turn it off to run from the menu bar and the Island only.

## Kiki

On Basic, you type to Kiki. On Pro, you can also hold ⌃Space or use the mic button in the Island. Hands-free "Hey Kiki" is off until you turn it on in Settings.

Kiki can answer questions, explain selected text or the clipboard, summarize a folder you pick, diagnose an error, point at a control in the front app, remember people and projects, add Calendar events, draft email in Mail, and capture notes or reminders. She can also open apps and sites, control music, set a timer, and change volume. Simple requests can use Apple's on-device model on macOS 26 or later when Apple Intelligence is available. Other requests go to heykiki.lol.

Actions that change something ask first, unless you turn on Always allow for that kind of action. Writing a draft file happens only after you approve the diff. Shell commands and file deletion are rejected. Risky tools such as sending a message or running a shortcut ask for confirmation.

Screen questions are paused in this build. The app does not ask for Screen Recording while that remains off.

## Permissions

HeyKiki asks only when you tap Allow or turn a feature on.

| Permission | Why |
|---|---|
| Automation › Spotify | Read what's playing and send play, pause, and skip. |
| Automation › Apple Music | Read and control the Music app. |
| Automation › Brave Browser | Read the open.spotify.com tab, and the page you ask about. |
| Automation › Mail, Notes | Draft email in Mail, and save notes you ask Kiki to capture. A draft is never sent by itself. |
| Reminders | Save a reminder you ask Kiki to capture, when Reminders access is allowed. |
| Accessibility (optional) | Media keys for the web player, reading selected text, pointing at controls, and typing or replacing text when you ask. Apps that do not expose a selection get one ⌘C only when you ask Kiki to work on that selection, and the clipboard is restored. |
| Microphone and Speech Recognition (optional) | Used while listening: hold ⌃Space, tap the mic, or turn on hands-free "Hey Kiki". Speech is transcribed on the Mac and is not recorded. |
| Notifications | A banner when a timer ends or an agent needs you. |
| Downloads folder | File names of finished downloads. |
| Calendars | The Calendar activity, or adding an event you ask for. |
| Bluetooth | The Bluetooth activity. |

Settings › Permissions shows each item with a reason, a live status, and Allow, or a link to System Settings if access was denied.

## Build, run, and test

```bash
./scripts/build-app.sh     # release build -> build/HeyKiki.app
./scripts/run.sh           # build if needed, then launch; passes variables from .env if present
swift run NudgeSelfTest    # self-tests; the runner prints passed and failed counts
./scripts/smoke-test.sh    # visual smoke test -> screenshots/ (git-ignored)
```

`scripts/signing-identity.sh` creates a self-signed "HeyKiki Local Signing" identity once, so permission grants survive rebuilds on that Mac. `HEYKIKI_ADHOC=1` signs ad hoc instead. Public downloads use Developer ID through `scripts/release.sh`. See [RELEASING.md](RELEASING.md) for signing, notarization, and the Sparkle appcast.

## Configuration

Copy `.env.example` to `.env` for a local run. `scripts/run.sh` forwards those variables. `.env` is git-ignored. Placeholder values such as `YOUR_...` are ignored. Older `NUDGE_*` names still work as a fallback.

| Variable | Purpose |
|---|---|
| `HEYKIKI_ENV` | `production` talks to `https://www.heykiki.lol`. `development` talks to `http://localhost:3000`. |
| `HEYKIKI_VOICE_URL` | Overrides the voice and license host. |
| `HEYKIKI_CHAT_URL` | Developer mode only. Exact chat URL; otherwise chat follows the voice host. |
| `HEYKIKI_DEVELOPER_MODE` | `1` enables the Developer menu. Local builds can also take `heykiki://dev/...` URLs. Release builds never take those URLs. |
| `HEYKIKI_AI_PROVIDER`, `HEYKIKI_AI_MODEL` | Optional assistant provider and model. Settings is the usual place to change these. |
| `HEYKIKI_AI_API_KEY` | Named in config scaffolding. The optional remote provider reads its key from the Keychain, not from this variable. |
| `HEYKIKI_SPOTIFY_CLIENT_ID` | Reserved. The app currently uses Spotify's local AppleScript, not the Web API. |

The copy macOS opens at login does not read `.env`. It uses `~/Library/Application Support/HeyKiki/config.json`, or production when that file sets nothing. See `Config/config.example.json`.

No API keys are required in the Mac app for the current feature set. Cartesia, OpenAI, Dodo, and Supabase secrets belong on the website server. Copy `website/.env.example` to `website/.env.local`.

## Website

`website/` is the Next.js 15 and Tailwind 4 site for [heykiki.lol](https://heykiki.lol): landing page, Google sign-in through Supabase, `/account`, and the small server the Mac app talks to.

```bash
cd website
npm install
npm run dev      # http://localhost:3000
npm test
npm run build
```

The app uses `/api/chat` for cloud answers, `/api/speak` for Kiki's voice, and `/api/license/activate`, `/api/license/validate`, and `/api/license/deactivate` for license keys. Download buttons serve `website/public/downloads/HeyKiki.dmg`. Auto-updates use Sparkle and `website/public/appcast.xml`.

SQL for accounts, analytics, and usage limits is in `supabase/migrations/`.

## Privacy

The Mac app has no account and no analytics. Island activities stay on the Mac. What can leave it, to heykiki.lol unless noted:

- A question the on-device model cannot answer goes to `/api/chat`, which asks OpenAI. Selected text is included only when you ask about it. A web lookup can also send a rough location derived from the internet address.
- When Kiki speaks with the natural voice, the sentence she is about to say goes to `/api/speak` (Cartesia). The text and audio are not stored by HeyKiki.
- The license key and Mac name are checked with Dodo Payments about once a day. The app keeps working offline for 7 days after the last successful check.
- Optional album artwork lookup uses Apple's public iTunes Search API with title and artist only. Turn it off in Settings › Music.
- An optional OpenAI-compatible provider you configure yourself is off by default, asks before sending task context, and keeps its key in the Keychain.

Kiki's memory stays in `~/Library/Application Support/HeyKiki`. The license file is `license.json` in that folder. Chat history, clipboard memory, the focus log, promises, and people live under `pro/`. The public privacy wording is on the website's privacy page. The website itself can collect analytics when Supabase is configured.

## Plans

Basic is $9/month or $86/year. Pro is $14.99/month or $144/year, with a 7-day free trial at checkout. The trial is Dodo's and requires a card. The app has no trial of its own.

Limits below are the defaults in `Sources/NudgeCore/Plan.swift` and `website/lib/limits.ts`. On-device answers are not counted.

| Plan | Cloud chats | Web lookups | Voice |
|---|---|---|---|
| Basic | 80/day, 1,500/month | 5/day, 60/month | none |
| Pro | 250/day, 3,000/month | 15/day, 150/month | 2,000 characters/day, 35,000/month |
| Trial | 60/day, 420 in total | 5/day, 30 in total | 1,500 characters/day, 10,000 in total |

**Basic** includes the Island, command panel, typed chat, smart actions, Spotify and Apple Music, timers, notes, reminders, browser tabs, and selected text.

**Pro** adds Kiki's voice, spoken alerts, morning brief and daily recap, pre-meeting briefs, promise reminders, clipboard memory by voice, rewrite and typing actions, rules, and the higher limits above. If the voice server cannot be reached, Kiki stays quiet and says so. The app does not switch to a different voice. Over a voice limit she stays quiet and still shows the answer as text.

Buy a key on the website, paste it in the welcome tour or Settings › Pro. The app re-checks it about daily. Without an active key the Island stays hidden.

Payment details are in [docs/DODO.md](docs/DODO.md). Account notes are in [docs/ACCOUNTS.md](docs/ACCOUNTS.md).

## Project layout

```
Sources/NudgeCore/      UI-free logic: models, layout, parsing, action validation, config
Sources/Nudge/          the app
Sources/NudgeSafeAudio/ small Objective-C helpers for AVFoundation exceptions
Sources/NudgeSelfTest/  dependency-free test runner
Resources/              Info.plist, icons, bundled sounds
Config/                 entitlements, example config, Sparkle public key
scripts/                build, run, signing, smoke tests, release
docs/                   planning and engineering notes
website/                Next.js site and app APIs
supabase/migrations/    SQL for the accounts database
```

## Still worth checking by hand

Live AirPods connect and disconnect notices, the Join button on a real Meet or Zoom event, and the volume HUD with the hardware volume keys have automated coverage, but they still need a manual check on a Mac.

## Credits

See [CREDITS.md](CREDITS.md) and [website/CREDITS.md](website/CREDITS.md). The website sky images are based on "Clouds Above a Meadow" by Andriy Nestruiev, used under the Pexels License. The site fonts are Inter, Instrument Serif, and Geist Mono under the SIL Open Font License.

## License

HeyKiki is released under the [MIT License](LICENSE). Copyright (c) 2026 Misbah Ansari.
