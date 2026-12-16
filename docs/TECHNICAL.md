# HeyKiki — technical notes

> Detailed engineering notes kept from the original README (HeyKiki was called Nudge before launch; Swift targets such as `Sources/Nudge` and `NudgeCore` keep the old name internally). See the root README for the overview.

A native macOS Dynamic Island (SwiftUI + AppKit). It wraps the MacBook notch with a black pill that
grows on hover and expands into a now-playing card with Spotify controls. It can also render AI
assistant activity, and runs **Kiki Actions**: a voice-first, on-device AI that can explain selected
text, summarize a folder you pick, and diagnose an error (see below).

- Notch-aware: placement uses `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`.
  On Macs or displays without a notch it becomes a floating capsule below the menu bar.
- Never steals focus. Clicks outside the pill go straight to the apps underneath. The Island only
  takes keyboard focus after you click it or press the hotkey.
- Uses no CPU when idle: no polling, and nothing redraws until something changes.

## Requirements
- macOS 14 or later. Apple silicon only (M1 or later). Intel Macs are not supported.
- Swift 5.10+ toolchain. The Xcode Command Line Tools are enough; full Xcode is not required.

## Build and run
```bash
cd ~/100xdevs/nudge-mac
./scripts/build-app.sh        # swift build -c release + assemble build/HeyKiki.app (signed with a local identity, see Signing)
./scripts/run.sh              # (re)launch build/HeyKiki.app; passes variables from .env if present
open build/HeyKiki.app          # or launch directly
swift build && .build/debug/NudgeSelfTest   # core logic self-tests (geometry, arbiter, parsing, config)
./scripts/smoke-test.sh       # visual smoke test -> screenshots/ (temporarily enables developer mode)
```
HeyKiki is a menu-bar accessory (`LSUIElement`), so it has no Dock icon. Use the capsule icon in the
menu bar for Settings and Quit.

## Using it
| Action | Result |
|---|---|
| Hover the notch | The Island grows; after a short delay it expands (can be turned off in Settings) |
| Click the Island | Pins it open (click again or click outside to close) |
| ⌃⌥N | Toggle the Island from anywhere |
| ⌃Space (hold to talk, let go to send; falls back to ⌃⌥Space, then ⌃⌥M) | Kiki Actions |
| Mic button (expanded Island) | Same as the voice shortcut; the keyboard button types a request instead |
| Esc | Cancels a running action anywhere (registered only while an action is on screen) |
| Esc / Space / ← → (while open) | Close / play-pause / previous / next |
| Right-click | Context menu (controls, Settings, Quit) |

URL scheme: `heykiki://toggle`, `heykiki://expand`, `heykiki://collapse`, `heykiki://preferences`,
`heykiki://control/toggle|next|previous`.

## Media sources
Two real sources sit behind the same `MediaSource` protocol. When both report, the one that is
actually playing wins; if both play, the one that started most recently wins (repeated updates
don't count as a new start, so it doesn't flip-flop).

**Spotify (desktop app):**
- It listens for `com.spotify.client.PlaybackStateChanged` distributed notifications.
- It reads and controls the player through Spotify's AppleScript dictionary.
- It polls position lightly (every 20 s) and only while a track is playing.
- HeyKiki never launches Spotify. When Spotify is not installed or not running, HeyKiki simply shows
  nothing and does not prompt.

**Spotify Web (Brave)**: open.spotify.com in Brave. There is no extension, nothing to install, no
Spotify login and no Spotify API:
- Reads tab titles and URLs (all windows) through Brave's AppleScript dictionary, and only while
  Brave is already running. HeyKiki never launches Brave.
- Polls every 2 s while a Spotify tab exists and every 8 s while Brave runs without one. Nothing
  runs when Brave is closed, because launch and quit are observed through NSWorkspace.
- The title is the signal. While a track plays, the tab title is `Track • Artist`. Any other
  title means paused: the last-known track stays on the Island, paused. Closing the tab removes it.
- **Controls** (play/pause, next, previous), only when the web player is the source shown:
  1. If Brave › View › Developer › **Allow JavaScript from Apple Events** is on, HeyKiki clicks the web
     player's own buttons (`data-testid` `control-button-playpause`, `control-button-skip-forward`,
     `control-button-skip-back`). This needs no Accessibility permission. It is on by default in
     Settings › Music ("Use Brave JavaScript when allowed").
  2. Otherwise HeyKiki sends system media keys, which needs **Accessibility** for HeyKiki.
  3. If neither is allowed, the Island shows one line, "Can't control Spotify in Brave", with the
     setting to enable (at most every 20 s), and Settings › Music shows the same hint.
  The Island flips play/pause immediately, then checks the tab for about 1 s (polling every 0.35 s
  while a press is pending). If the tab didn't change, it reverts and shows the hint. Pausing or
  playing in Brave itself is picked up on the next 2 s poll.
- **Artwork**:
  - Apple Music gives no artwork URL, so it uses the same optional lookup described below.
  - With Brave's JavaScript allowed, HeyKiki uses the largest `navigator.mediaSession` artwork.
  - Otherwise, if **Look up album artwork** is on (default; Settings › Music), HeyKiki asks Apple's public
    iTunes Search API once per song with only the normalized title and first artist
    (`itunes.apple.com/search`, no cookies, 6 s timeout, your region's store). The best match
    (exact/prefix title + an overlapping artist) is upscaled to 600×600, cached in memory and on disk
    (`~/Library/Caches/lol.heykiki.app/`, keyed by `title|artist`; misses are remembered for 24 h),
    and crossfades in. With no match the placeholder stays. Ads are never looked up.
- With JavaScript allowed, HeyKiki also reads album, play state, position and duration from the page.
  If the Brave setting is off, HeyKiki silently falls back to the tab title and retries once a minute.

Other sources can be added by implementing the `MediaSource` protocol (see `docs/PLAN.md`).

## Island activities
All are native, need no installs or network, and can be switched off in **Settings › Activities** (the README also covers clipboard clips, Bluetooth and the volume HUD).
Music and a running timer always win over short notices. While you have the Island expanded on music
or a timer, short notices wait and appear once it collapses. They dismiss themselves after a few
seconds and never change the layout of what's underneath.

| Activity | Default | What it does |
|---|---|---|
| **Focus timer** | on | Timer button in the expanded Island (when nothing is playing) → **25** focus / **5** break / custom minutes (−/+, remembered). Also under menu bar › Focus Timer (25, 5, 15, 45, 60, pause/resume, stop). Compact: countdown ring + time. Expanded: big time, progress bar, pause/resume, stop. Ends with a gentle notice and a quiet "Glass" sound (sound can be turned off). The timer outranks music in the Island; music keeps playing. |
| **Battery** | on | Event-driven (`IOPSNotificationCreateRunLoopSource`, no polling). Brief notice with percentage when the charger connects ("Charging", bolt icon) or disconnects ("On battery"), and once at 20% and once at 10% while on battery. Silent on Macs without a battery. |
| **Downloads** | on | kqueue `DispatchSource` on `~/Downloads` (no polling). When a new file appears and its size is stable, shows its Finder icon and name; click the notice to reveal it in Finder. `.crdownload`, `.download`, `.part`, `.partial`, `.tmp`, `.opdownload`, `.filepart`, `.aria2`, hidden and `~$` files are ignored. macOS asks once for Downloads folder access; if denied, Settings shows how to allow it and nothing else happens. |
| **Calendar** | on (after you allow Calendars) | EventKit. It starts only once Calendar access is allowed (Settings › Permissions); launch never prompts. A set time before (1, 5, 10 or 15 min; default 5) the next timed event (all-day events are skipped) shows the title and "in 5 min · 5:18 PM", with a **Join** button if the event's URL, location or notes contain a Google Meet, Zoom or Teams link (it only opens the link). One timer per upcoming event; refreshes on calendar changes and on wake. |

## Kiki Actions (on-device AI)
Hold ⌃Space (or press the mic button), say what you want, let go. Or click the keyboard button and type.
Questions Kiki can't answer on the Mac go to heykiki.lol (see "Answers from heykiki.lol" below).

| Action | What it reads | Writes |
|---|---|---|
| **Explain selected text** | The selection in the front app via Accessibility (`AXSelectedText`). Apps that don't expose it (browsers, Electron) get one ⌘C, and your clipboard is put back. | nothing |
| **Explain what you copied** | The clipboard, only when you explicitly say "copied"/"clipboard" | nothing |
| **Summarize a folder** | A folder you pick (read-only). Skips `.git`, `node_modules`, `.build`, `build`, `DerivedData`, `Pods`, large (>64 KB) and binary files, and secret-looking files (`.env`, keys, certificates, credentials) | nothing |
| **Diagnose an error** | The error you selected, typed or pasted | Optionally a draft note `KIKI_FIX.md` (or a new `.md`) in the project root, **only after you approve the diff**; an existing `KIKI_FIX.md` is backed up first (`KIKI_FIX.md.kiki-backup-<time>`). It never overwrites your own notes or source files. |

Everything else (running shell commands, deleting files, editing source, website or account
automation, continuous mic or screen capture) is **not implemented** and is rejected by the validator.

How it works: the model only *proposes* a typed action as JSON (`explain_selection`, `explain_clipboard`,
`summarize_folder`, `diagnose_error`, `write_draft_file`); `ActionValidator` checks it (allowed kind,
paths inside the picked project, no secret files, size limits) before anything runs. The Island shows
the live state: idle → listening → transcribing → thinking → planning → running (timeline of steps) →
needs approval (diff) → completed / error (Retry re-runs only the failed step). Collapsed while running,
the Island shows a progress ring. Esc or Cancel stops it and cancellation reaches every step.
AI sessions outrank music, timers and notices; notices wait until the session closes.

**Providers** (Settings › Kiki voice):
- **Speech → text**: Apple on-device speech recognition (`requiresOnDeviceRecognition`). Audio is not
  recorded or stored. The mic runs only while listening. After the mic button or the shortcut, everything is read once a
  second has passed, however quiet. If it can't work (Dictation off, speech files missing, a silent microphone) Kiki says
  which and offers typing (`SpeechTrouble.swift`).
- **On-device model (default)**: Apple Intelligence via FoundationModels (macOS 26+). If Apple
  Intelligence is off or unsupported, HeyKiki says so ("turn it on in System Settings › Apple Intelligence
  & Siri") instead of falling back to anything remote.
- **Ollama (optional)**: `http://127.0.0.1:11434`, local only.
- **OpenAI-compatible (optional, off)**: base URL + model + API key stored in the **Keychain**. It also
  needs "Allow sending task context to this provider" and shows a warning, because the task text and
  file excerpts then leave the Mac. No key is shipped or committed.
- **Speak responses aloud** (off by default) uses the system voice.
- Logs do not include your prompts or results (only the developer-mode audio-file test logs its transcript). Pasted errors are passed through `Redactor` (keys, tokens and passwords masked) before they reach a model or a draft note.

### Answers from heykiki.lol
`website/lib/chat-handler.ts` (`/api/chat`) asks OpenAI through the Responses API, the only one where this model can think and
use tools, and passes the reply on in the chat-completion form that released apps read (`chat-responses.ts`).

- **How long it thinks:** one value, `CHAT_REASONING_EFFORT` in `website/lib/chat-effort.ts`: `low,medium,high` for chit-chat,
  other questions, and requests with several steps or a tool. An environment variable of the same name wins.
- **How long the app waits:** it sends `waits`, the seconds it gives the first word (25). Apps that don't, 1.0.0 (16) and older,
  can give up after 8, so they never get the high level. Release the app before turning the levels up.
- **Times:** the server logs `first_word` and `usage` (total time and tokens) with `kind` and `effort`, never any text. The app
  logs "cloud chat: first word after … s". `cd website && npm run chat-times` compares thinking with none, using your own key.
- **Looking things up:** the weather, news, prices, scores. The app sends `search: true`, and for a question that may need it the
  server adds OpenAI's own web search (`website/lib/chat-lookup.ts`), at most two searches an answer. The card says "Looking it
  up…", then shows the answer with up to three links under it (OpenAI requires them to be visible and clickable).
  - *Limits:* `search` in `website/lib/limits.ts`: 5 a day on Basic, 15 on Pro, 5 in the trial, monthly caps, and a ceiling for
    everybody together. One is taken before OpenAI is asked and given back if she didn't search. With none left she opens a
    search in the browser and says so. `LIMIT_GLOBAL_SEARCH_DAY=0` switches it off, `LIMIT_BASIC_SEARCH_DAY=0` only for Basic.
  - *Pages are untrusted:* tool calls after a search are dropped, so a page can't make her do anything on the Mac; in later
    prompts such an answer is marked as coming from web pages; a link must be a public web address, checked on the server, when
    it arrives and when it is clicked. A question that comes with selected text or anything else from the screen never searches.
  - *Place:* the country and time zone with every question she may look up, and the city when the answer may depend on it, as
    Vercel works them out from the internet address. The Mac's location is never asked for.
  - *Time:* the app waits up to 40 s once a search has started. The server logs `looking_up` and the number of searches.
- **Tools:** `KikiTools.swift` and `website/lib/chat-tools.ts` hold the same list (`npm test` compares them). The app runs the
  tool and its result is the answer; nothing goes back to the model.
- **The tab in front:** "what tab am I on" is answered on the Mac (`MacQuery.swift`), and `get_active_tab` does the same when
  the model has to work out what was meant. It reads only the tab in front, or names the app in front when that isn't a
  browser. Every tab is listed only when asked for.

### Permissions
The first time HeyKiki talks to Spotify, macOS shows an **Automation** prompt: "HeyKiki wants access to
control Spotify". Click **OK**.

If you denied it, the Island shows a notice. You can re-enable it in System Settings → Privacy &
Security → Automation → HeyKiki → Spotify.

For Spotify Web (Brave), you may see:
- **Automation › Brave Browser**, the first time HeyKiki reads Brave's tabs. If you deny it, the
  Island shows one notice and HeyKiki checks only every 30 s after that.
- **Accessibility**, the first time you press a web player control while Brave's JavaScript from
  Apple Events is off. HeyKiki asks at most once per launch. Settings › Music shows the status and has a
  **Grant…** button. Without it (and without Brave's JavaScript setting) controls cannot reach the tab;
  metadata still works. Accessibility is also what lets "explain selected text" read the selection.
- Media keys go to whatever macOS considers the current Now Playing app. If another app took over
  Now Playing, the key goes there.

Kiki Actions: **Microphone** and **Speech Recognition**, the first time you use voice (the usage strings
say audio stays on the Mac). Picking a folder uses the standard Open panel (no extra permission).
Typing a request needs neither.

Activities: **Downloads folder** access (asked once when Downloads is on) and **Calendars** (asked
only when you turn Calendar on). Info.plist carries usage strings for exactly these plus Apple Events.

Screen Recording is never needed by the app itself (only `smoke-test.sh` screenshots use it).

### Signing (why permissions now survive rebuilds)
Ad-hoc signing gives every build a new code hash, so macOS silently invalidated the Accessibility
grant after each rebuild. That was the root cause of "Spotify Web controls do nothing".
`scripts/signing-identity.sh` creates a self-signed code-signing identity, "HeyKiki Local Signing",
once. It lives in its own keychain under `~/Library/Application Support/HeyKiki/signing/`, which is not
in your keychain search list. `build-app.sh` then signs with a fixed designated requirement
(`identifier "lol.heykiki.app" and certificate leaf = H"…"`), so Accessibility, Automation, Microphone
and Speech grants persist across rebuilds. If the identity can't be used, the build falls back to ad-hoc
signing (`HEYKIKI_ADHOC=1` forces it). After the switch, re-grant each permission once.

### Island stays fixed during Space switches / full screen
The panel uses `[.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]`, a level above the
menu bar, `isMovable = false`, and ignores drags. On top of that it is placed in its own window-server
space at the highest absolute level (`StickySpace`, private SkyLight calls resolved at runtime), so a
three-finger swipe, ⌃←/⌃→ or a full-screen animation does not slide it with the desktop. The frame
is re-pinned without animation on Space and screen changes. If a future macOS removes those calls it
silently falls back. To disable it: `defaults write lol.heykiki.app IslandStickySpace -bool NO`.

## Configuration (placeholders only)
Nothing is required to run. For later use:
- `.env.example`: copy it to `.env` (git-ignored). `scripts/run.sh` passes the values to the app.
- `Config/config.example.json`: copy it to `~/Library/Application Support/HeyKiki/config.json`.

| Variable | Purpose |
|---|---|
| `HEYKIKI_SPOTIFY_CLIENT_ID` | Reserved for a future Spotify Web API integration (unused today) |
| `HEYKIKI_AI_PROVIDER`, `HEYKIKI_AI_MODEL`, `HEYKIKI_AI_API_KEY` | Legacy placeholders. Kiki Actions use Settings › Kiki voice, and the remote API key lives in the Keychain, never in files |
| `HEYKIKI_ENV` | `production` (default) sends Kiki's voice and licence checks to `https://www.heykiki.lol` (heykiki.lol redirects there). `development` sends them to `http://localhost:3000`. The login copy does not see `.env`; set `"env"` in config.json for that copy |
| `HEYKIKI_VOICE_URL` | Optional exact voice URL. Overrides `HEYKIKI_ENV`. Licence checks use the same host |
| `HEYKIKI_DEVELOPER_MODE` | `1` enables the Developer menu and, in a local build, `heykiki://dev/...` URLs |

Values that look like placeholders (`YOUR_…`, `<…>`, `changeme`) are ignored. Never commit real keys.

### Developer mode (testing only; hidden in production)
`scripts/dev.sh` opens a `heykiki://dev/...` link with a key from a private file on this Mac
(`~/Library/Application Support/HeyKiki/dev-link-key`). A link without it, such as one on a website, does nothing.
```bash
defaults write lol.heykiki.app NudgeDeveloperMode -bool YES && ./scripts/run.sh
./scripts/dev.sh mock-media        # fake tracks to exercise animations (…/off to stop)
./scripts/dev.sh assistant-demo    # listening → thinking → task progress → speaking
./scripts/dev.sh notice            # sample notification
./scripts/dev.sh timer/1500        # start a focus timer of N seconds (default 10)
./scripts/dev.sh timer-picker      # expanded Island with the timer presets
./scripts/dev.sh timer-pause       # pause / resume;  `timer-done` ends it now
./scripts/dev.sh battery/charging  # …/unplugged, …/low  (sample notices; real events need the charger)
./scripts/dev.sh download          # sample "download finished" notice (file in HeyKiki's support folder)
./scripts/dev.sh calendar          # sample meeting with a placeholder Meet link
./scripts/activities-test.sh       # screenshots of all of the above into build/shots
./scripts/dev.sh "ai/ask?text=summarize%20this%20folder&project=$PWD"   # real action, no folder picker
./scripts/dev.sh "ai/ask?text=diagnose%20this%20error&project=/tmp/p&pastefile=/tmp/err.txt"
./scripts/dev.sh ai/approve        # …/reject, …/cancel, …/retry, …/dismiss, …/view
./scripts/dev.sh "ai/transcribe?file=/path/q.aiff"   # on-device speech from an audio file (&run=1 to execute)
./scripts/dev.sh ai/preview/approval   # listening|typing|transcribing|thinking|planning|running|background|approval|error|completed
./scripts/dev.sh "webtrack?title=Song&artist=Artist"  # pretend the Brave tab shows this track (artwork lookup)
./scripts/dev.sh fullscreen-test   # own window → full screen → back (Island pinning check)
./scripts/dev.sh state             # writes ~/Library/Application Support/HeyKiki/debug-state.json
defaults delete lol.heykiki.app NudgeDeveloperMode && ./scripts/run.sh   # back to production
```

## What was tested (MacBook Pro 14", notch, macOS 27.0.1, Command Line Tools Swift 6.4)
- `swift build -c release` compiles with no errors. `NudgeSelfTest` passes 90 of 90 checks
  (31 new ones for timer math, priority/holding of notices, battery events and thresholds, the
  downloads filter, meeting-link detection and the timer layout).
- **Activities (developer triggers + screenshots `a01`–`a13`):** timer presets, compact and expanded
  timer, paused timer, timer-done notice, sample download / battery charging / unplugged / low /
  calendar-with-Join notices. A download notice posted while the timer was expanded was held
  (state stayed `timer`), appeared right after collapse and auto-dismissed after 5 s.
  A real 4 s timer ran out and showed the completion notice and played the sound.
- **Downloads, live:** creating `nudge-download-test-….txt.crdownload` in ~/Downloads showed nothing;
  renaming it to `.txt` showed the notice with the file's Finder icon within about 2 s. The test
  file was then deleted.
- CPU with activities on: idle 0.15% avg over 10 s (68 MB RSS); compact running timer 0.2%.
- **Spotify Web (Brave), live:** with open.spotify.com playing in Brave, the production build showed
  the real track, `Ik Vaari Aa (From "Raabta")` by `Pritam, Arijit Singh`, with the web badge and
  the playing equalizer, within about 2 s of launch. No Automation prompt appeared on this Mac.
- **Web controls without Accessibility, live:** `heykiki://control/toggle` did not change Brave's
  playback. HeyKiki showed one "Allow HeyKiki to send media keys" notice and the system Accessibility
  prompt, as designed.
- `build/HeyKiki.app` launches as a menu-bar accessory app (no Dock icon).
- The pill sits flush to the top edge and is centered on the notch. The detected notch is 185×32 pt.
  Screenshots cover compact, hovered, the track-change banner, compact and expanded media, the next
  track (long title truncation), the assistant phases, a notice, expanded idle, and the transparent
  surroundings.
- Click-through: `ignoresMouseEvents` is `true` when the pointer is outside the pill and `false`
  over it (read from the debug state).
- CPU, sampled with `ps` over 5 s:
  - 0.0% idle with the pointer still, about 53 MB RSS.
  - About 6% while the mock track plays (equalizer at 15 fps).
  - Short spikes only while the mouse moves over the Island.

### Kiki Actions and the three bug fixes (2026-10-23, same Mac)
- `NudgeSelfTest`: 206 of 206 pass (action validation, forbidden shell/delete, clipboard only on
  request, folder scanner skips and secret detection, redaction, line diff, task state machine incl.
  cancel and retry-only-failed-step, artwork title matching).
- **On-device model available** (`appleModel = Available`, macOS 27.0.1).
- **Summarize nudge-mac, live:** real on-device summary; "Read 79 files in 18 folders (read-only).
  Skipped .build, .git, build. Ignored 1 secret-looking file."
- **Diagnose, live:** a pasted Swift error → on-device diagnosis → approval card with the diff →
  approve created `KIKI_FIX.md` in a temp project; a second run showed "Update KIKI_FIX.md?" and kept
  `KIKI_FIX.md.kiki-backup-…`; reject → "Cancelled. No changes were made."; the user's own `NOTES.md`
  in the temp project was untouched. The temp project was deleted afterwards.
- **Speech, live:** `say -o q.aiff "Summarize this folder"` → on-device recognition → "Summarize this folder".
- State screenshots `b01`–`b10` (listening, typing, transcribing, thinking, planning, running,
  collapsed progress ring, approval with diff, error with Retry, completed).
- **Artwork, live:** for "Soch Na Sake (From "Airlift)" / "Arijit Singh, Tulsi Kumar" the lookup hit
  the right album cover (600×600) and it crossfaded in; cached to disk.
- **Web controls, live:** with Accessibility not granted and Brave JavaScript off, a toggle flipped
  the Island optimistically, reverted about 1 s later and showed "Can't control Spotify in Brave —
  Enable Brave › View › Developer › Allow JavaScript…".
- **Pinning, live:** during an own window's full-screen enter and exit, the Island's window
  bounds stayed `376,0 760×320` in all 30 samples (every 0.25 s) and it stayed visible on top
  in the screenshots.
- Idle CPU 0.0% (about 110 MB RSS after AI use).

## Not verified / limitations
- **Kiki Actions, not verified live:** live microphone dictation (tested via an audio file);
  "explain selected text" (needs Accessibility, not granted during testing); Ollama and
  OpenAI-compatible providers (no server/key configured); TTS. The on-device model's answers can be
  shallow or wrong: always review a draft before approving.
- If another app owns ⌃Space, HeyKiki falls back to ⌃⌥Space, then ⌃⌥M, and Settings › Kiki voice shows which
  shortcut is active.
- **Space switching:** the test Mac has a single desktop Space, so ⌃←/⌃→ swipes were not tested; only
  the full-screen transition was.
- **Activities, not verified live:** real charger plug/unplug and real 20%/10% events (only the
  sample notices and the event logic in self-tests); a real calendar event and the Calendar
  permission prompt (Calendar stays off by default and was not turned on); clicking the Join button
  and clicking a download notice to reveal it in Finder (no synthetic clicks); the menu-bar Focus
  Timer submenu by hand; the haptic at timer end (only on Force Touch trackpads).
- Downloads detects files that appear in the folder's top level only (not inside subfolders). Very
  large downloads written in place without a partial extension are announced once their size stops
  changing for ~1 s (gives up waiting after ~30 s).
- In compact mode a short notice briefly covers music or the timer, then the Island returns.
- **Spotify Web, not verified live:**
  - Play/pause, next and previous actually reaching Brave, via either JavaScript (Brave setting off)
    or media keys (Accessibility not granted) — the user must enable one of them.
  - The paused tab-title format. It is expected to be a page title without " • ", but was not
    observed, to avoid pausing your music.
  - The JavaScript path (JavaScript from Apple Events was off in Brave). The `data-testid` selectors
    it uses (`control-button-playpause`, `control-button-skip-forward`, `control-button-skip-back`,
    `playback-position`, `playback-duration`) may change whenever Spotify updates its web player.
  - Without JavaScript there is no progress bar; artwork comes from the iTunes lookup.
- Other web limitations:
  - Only Brave is supported.
  - When several Spotify tabs are open, the one with a `Track • Artist` title wins.
  - Ads and podcasts show whatever the tab title says.
- **Spotify is built but unverified.** Spotify was not installed on the test Mac, so the live
  metadata, controls and Automation prompt have not been exercised.
- Not verified by hand:
  - Real mouse clicks and the outside-click collapse.
  - The ⌃⌥N hotkey and the keyboard shortcuts.
  - External or multiple displays.
  - Reduce Motion.
  - VoiceOver labels.
  - Launch at login.
- Local `scripts/build-app.sh` uses a self-signed identity so permissions survive rebuilds on this Mac.
  That signature is not for distribution. Public builds from `scripts/release.sh` are Developer ID
  signed, notarized and stapled, and they open normally on other Macs.
- With the Command Line Tools only, SwiftUI's `@State` macro plugin is unavailable, so the project
  uses a small `LocalState` wrapper instead. Its behavior is identical.

## Layout
```
Package.swift            NudgeCore (library), Nudge (app + Sparkle 2, ships as HeyKiki.app), NudgeSelfTest (test runner)
Sources/NudgeCore/       models, arbiter, geometry, parsing, assistant protocol, config
Sources/Nudge/           App/ Window/ Island/ Media/ AI/ Pro/ ClaudeCode/ Activities/ Onboarding/ Preferences/ Design/ Support/
Sources/NudgeHook/       Claude Code hook command
Sources/NudgeSelfTest/   dependency-free tests
Resources/Info.plist     bundle id lol.heykiki.app, LSUIElement, NSAppleEventsUsageDescription, heykiki:// scheme, Sparkle feed URL
scripts/                 build-app.sh, release.sh, sparkle.sh, signing-identity.sh, run.sh, smoke-test.sh, make-icon.swift
docs/PLAN.md             stages and architecture
```
