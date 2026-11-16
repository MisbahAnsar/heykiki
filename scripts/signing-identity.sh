#!/usr/bin/env bash
# Creates (once) a local, self-signed code-signing identity for HeyKiki so that macOS privacy grants
# (Accessibility, Automation, Microphone, Speech) survive rebuilds.
#
# Why: ad-hoc signing ("codesign --sign -") makes the designated requirement the binary's cdhash,
# which changes on every build, so System Settings silently stops trusting each new build.
# A stable certificate gives a stable requirement: identifier "lol.heykiki.app" + this certificate.
#
# Everything stays on this Mac, in a dedicated keychain that is NOT added to your keychain search list:
#   ~/Library/Application Support/HeyKiki/signing/heykiki-signing.keychain-db
# The private key never leaves that keychain; nothing is uploaded, nothing is trusted system-wide.
# (The pre-rename identity in ~/Library/Application Support/Nudge/signing is left alone; it is no longer used.)
# Prints the identity's SHA-1 on stdout. Delete the folder to remove it.
set -euo pipefail
DIR="$HOME/Library/Application Support/HeyKiki/signing"
KC="$DIR/heykiki-signing.keychain-db"
PWF="$DIR/keychain-password"
NAME="HeyKiki Local Signing"
mkdir -p "$DIR"; chmod 700 "$DIR"

if [ ! -f "$KC" ]; then
  umask 077
  head -c 24 /dev/urandom | base64 | tr -d '/+=' > "$PWF"
  PW="$(cat "$PWF")"
  TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
  cat > "$TMP/cfg" <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CFG
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cfg" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/id.p12" -passout "pass:$PW" >/dev/null 2>&1
  security create-keychain -p "$PW" "$KC" >/dev/null
  security set-keychain-settings "$KC"            # no auto-lock
  security unlock-keychain -p "$PW" "$KC"
  security import "$TMP/id.p12" -k "$KC" -P "$PW" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PW" "$KC" >/dev/null 2>&1
fi
security unlock-keychain -p "$(cat "$PWF")" "$KC"
security find-certificate -c "$NAME" -Z "$KC" | awk '/SHA-1 hash:/ {print $3; exit}'
