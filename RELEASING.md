# Releasing HeyKiki

What it takes to turn this checkout into a build people can download. Secrets named here live in the
login Keychain, never in the repository: the Developer ID certificate, the `heykiki-notary` notarytool
profile, and Sparkle's EdDSA **private** key.

Apple silicon only (arm64). Intel Macs are not supported. Minimum macOS is 14.0.

## 1. What exists today

- `./scripts/build-app.sh` builds a **Release** arm64 binary (`swift build --arch arm64 -c release`) and
  assembles `build/HeyKiki.app` (main app, `Contents/Helpers/heykiki-hook`, Sparkle.framework, menu bar
  and app icons, `Resources/Info.plist`). It fails if any Mach-O in the bundle is not arm64-only.
- It prints `Build warnings: 0 (release)` when the build is clean. The linker's
  `ld: warning: search path '/Library/Developer/CommandLineTools/...' not found` lines are ignored: they come from SwiftPM
  running on the Command Line Tools without Xcode, not from the code. Any other warning is listed; `STRICT=1` makes it fail.
  For a full check, build once in a fresh folder: `swift build --arch arm64 -c release --scratch-path /tmp/hk-release-check`
  (incremental builds only show warnings for files they recompile).
- Local signing: `scripts/signing-identity.sh` creates a self-signed "HeyKiki Local Signing" identity in a
  private keychain so macOS privacy grants survive rebuilds on this Mac. That signature means nothing to other Macs.
  `HEYKIKI_ADHOC=1` signs ad hoc instead. Public builds use Developer ID via `scripts/release.sh`.
- Version: `Resources/Info.plist` has `CFBundleShortVersionString` 0.1.0 and `CFBundleVersion` 1. For a release, stamp the
  bundle without editing the plist: `HEYKIKI_VERSION=1.0.0 HEYKIKI_BUILD=42 ./scripts/build-app.sh`.
  `CFBundleVersion` must go up on every release (Sparkle compares it).
- Settings › About shows "Version x (build)" and has Copy version for bug reports, plus Check for Updates.

## 2. Release checklist (in order)

1. `swift run --arch arm64 NudgeSelfTest` reports `0 failed`.
2. Clean warning check (above) shows 0 compiler warnings.
3. `Config/sparkle-public-key.txt` holds the real EdDSA public key from `generate_keys` (not `REPLACE_ME`).
4. Bump the version and build number.
5. Optional release notes: `Config/release-notes/<version>.md` (copied next to the DMG for `generate_appcast`).
6. `HEYKIKI_VERSION=… HEYKIKI_BUILD=… HEYKIKI_SIGN_ID=<cert SHA-1> ./scripts/release.sh`
   (build, Developer ID sign inside-out, notarize app, staple, DMG, notarize DMG, staple, Gatekeeper,
   Sparkle appcast, copy latest DMG into `website/public/downloads/`).
   The DMG step (`scripts/make-dmg.sh`) has Finder save the window layout, so run it from a logged-in desktop, allow
   the terminal to control Finder, and eject any mounted "HeyKiki" volume first. To check the layout alone:
   `./scripts/make-dmg.sh build/HeyKiki.app /tmp/HeyKiki-test.dmg`
7. macOS will ask for the login password so `codesign` can use the Developer ID key. Type it and click
   **Always Allow**.
8. Test the stapled build on a second Mac (or a fresh user account) with no prior permissions: first launch, Kiki's hello
   from the notch, the welcome tour, every Allow button, ⌃Space, hands-free. The app should open normally
   (signed and notarized); there is no "open anyway" step.
9. Deploy the website so `https://heykiki.lol/downloads/HeyKiki.dmg` and `https://heykiki.lol/appcast.xml` update.

## 3. Developer ID signing (needs the Apple Developer Program)

Needed: an Apple Developer Program membership and a **Developer ID Application** certificate in the login keychain.
`scripts/release.sh` signs with the certificate SHA-1 (`HEYKIKI_SIGN_ID`), `--options runtime --timestamp`,
and **does not** use `--deep` for signing.

Inside-out order (Sparkle, non-sandboxed):

1. `Sparkle.framework` `Installer.xpc`
2. `Downloader.xpc` (`--preserve-metadata=entitlements`)
3. `Autoupdate`
4. `Updater.app`
5. `Sparkle.framework`
6. `heykiki-hook` (`--identifier lol.heykiki.app.hook`)
7. `HeyKiki.app` with `Config/HeyKiki.entitlements`

Then `codesign --verify --deep --strict`.

Entitlements in `Config/HeyKiki.entitlements`:

- `com.apple.security.device.audio-input` (microphone: ⌃Space and hands-free "Hey Kiki")
- `com.apple.security.automation.apple-events` (Spotify, Brave, Music, Notes)
- `com.apple.security.personal-information.calendars` (Calendar activity; Reminders for Pro capture)
- No App Sandbox: HeyKiki reads other apps' state and posts media keys, which the sandbox doesn't allow.

`Info.plist` already has every usage string (microphone, speech, calendars, reminders, Apple Events, Bluetooth,
Downloads). Check they still match what the app does before each release.

Moving from the local identity to Developer ID changes the code signature, so users of local builds are asked for
permissions again once. That is expected.

## 4. Notarization

Needed: an app-specific password or an App Store Connect API key for `notarytool`, stored in the Keychain with
`xcrun notarytool store-credentials heykiki-notary …`. `notarytool` and `stapler` ship with the Command Line
Tools (`/Library/Developer/CommandLineTools/usr/bin`), so no Xcode is needed. `scripts/release.sh` runs sections 3, 4 and 5 end to end.

```bash
ditto -c -k --keepParent build/HeyKiki.app build/HeyKiki.zip
xcrun notarytool submit build/HeyKiki.zip --keychain-profile heykiki-notary --wait
xcrun stapler staple build/HeyKiki.app
spctl --assess --type execute -vv build/HeyKiki.app           # "source=Notarized Developer ID"
```

If notarization fails, `xcrun notarytool log <id> --keychain-profile heykiki-notary` lists the reasons (usually a
missing `--options runtime`, a missing timestamp, or an unsigned nested binary).

The DMG is signed with the same Developer ID, notarized and stapled. Gatekeeper on the DMG:

```bash
spctl -a -t open --context context:primary-signature -vv build/HeyKiki-<version>.dmg
xcrun stapler validate build/HeyKiki.app build/HeyKiki-<version>.dmg
```

## 5. Auto-updates (Sparkle 2)

Sparkle 2.10.1+ is linked on the **Nudge** target only. The app starts one `SPUStandardUpdaterController` at launch.
`SUFeedURL` is `https://heykiki.lol/appcast.xml`. The public EdDSA key is injected as `SUPublicEDKey` from
`Config/sparkle-public-key.txt` (or `HEYKIKI_SPARKLE_PUBLIC_KEY`). Automatic checks are on (`SUEnableAutomaticChecks`)
every 24 hours (`SUScheduledCheckInterval` 86400). Settings › About has "Check for Updates…" and a toggle bound to
Sparkle's `automaticallyChecksForUpdates`. `scripts/release.sh` fails if the public key is missing or still `REPLACE_ME`.

### First-time keys (run once, on this Mac)

After a local `swift build --arch arm64` so Sparkle's tools exist under `.build/artifacts`:

```bash
# Prints the public key and stores the private key in the login Keychain. Never commit the private key.
"$(find .build/artifacts -name generate_keys -type f | head -1)"
```

Paste the printed public key into `Config/sparkle-public-key.txt` (one line, no quotes), replacing `REPLACE_ME`.

Export a backup of the **private** key to a file that is not in this repo (USB, password manager). The filename
patterns `sparkle-eddsa-private*`, `sparkle_private_key*`, `eddsa_priv*` and `*.sparkle-private` are gitignored:

```bash
"$(find .build/artifacts -name generate_keys -type f | head -1)" -x ~/Documents/sparkle-eddsa-private.key
```

Restore later with `generate_keys -f <file>`. Keep that backup off the repo and off iCloud if you can.

### Each release

`scripts/release.sh`, after the DMG is notarized and stapled:

1. Copies `build/HeyKiki-<version>.dmg` into `build/releases/` (and `website/public/downloads/`).
2. Copies optional `Config/release-notes/<version>.md` next to that DMG as `HeyKiki-<version>.md`.
3. Runs Sparkle's `generate_appcast --download-url-prefix https://heykiki.lol/downloads/` on `build/releases/`.
   That signs each archive with the Keychain private key and writes `appcast.xml`.
4. Copies `build/releases/appcast.xml` to `website/public/appcast.xml`.
5. Copies the same DMG to `website/public/downloads/HeyKiki.dmg` (the "latest" link).

Every update must be Developer ID signed **and** notarized, or Gatekeeper rejects it after Sparkle installs it.

## 6. Things to decide before the first public release

- The Free build still contains Pro, licence and Spotify-in-Brave code (see `COORDINATION.md` §8). Decide whether to hide
  those tabs before shipping.
- The licence re-check calls the host in `config.json`'s `voiceURL`; make sure that host is live, because a 404 from it
  removes a local licence.
